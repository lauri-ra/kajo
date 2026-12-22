import Foundation
import KajoAgents
import Observation

/// Fabricates provider events so the island can be driven by hand.
///
/// This is the whole of M1's ingest layer, and it exists because the alternative
/// — reaching a state like "two approvals waiting, one of them older" by running
/// real agents until it happens — makes the interface untestable in practice.
/// The events it emits are the same type a real hook will produce, so nothing
/// downstream knows the difference.
@Observable
final class EventSimulator {

    /// One pretend agent. Three of them, with deliberately different naming
    /// material, because the collapsed headline is built from a project name and
    /// each rung of the naming ladder produces a different-looking one.
    private struct Agent {
        let sessionID: AgentSessionID
        let project: ProjectIdentity
    }

    /// A request that has been raised and can still be answered. The identifiers
    /// have to be kept: resolving is matched by recomputing the item's id from
    /// them, so an answer built with the wrong turn clears nothing.
    private struct Request: Equatable {
        let sessionID: AgentSessionID
        let turnID: String
        let toolCallID: String?
    }

    private let store: AttentionStore

    private let agents = [
        Agent(
            sessionID: AgentSessionID(provider: .claudeCode, providerSessionID: "sim-claude-1"),
            project: ProjectIdentity(repositoryRoot: "/Users/dev/Code/kajo", gitBranch: "main")
        ),
        Agent(
            sessionID: AgentSessionID(provider: .claudeCode, providerSessionID: "sim-claude-2"),
            project: ProjectIdentity(repositoryRoot: "/Users/dev/Code/api", worktreeName: "auth-api")
        ),
        Agent(
            sessionID: AgentSessionID(provider: .codex, providerSessionID: "sim-codex-1"),
            project: ProjectIdentity(workingDirectory: "/Users/dev/Code/website")
        ),
    ]

    /// Newest last, so ending a session ends the one most recently started.
    private var startedIDs: [AgentSessionID] = []

    private var pendingRequests: [Request] = []
    private var queueDemoTask: Task<Void, Never>?

    /// Spreads consecutive actions across the running sessions, so two approvals
    /// produce two differently named headlines rather than one item twice.
    private var cursor = 0

    /// A short-lived approval, for watching the expiry clock work. The real
    /// lifetime is ten minutes, which is far too long to sit and watch.
    static let demoExpiry: TimeInterval = 15
    private static let queueDemoStepDelay: Duration = .seconds(5)

    init(store: AttentionStore) {
        self.store = store
    }

    // MARK: - What the menu can offer

    var canStartSession: Bool { startedIDs.count < agents.count }
    var hasLiveSession: Bool { !startedIDs.isEmpty }
    var hasResolvableRequest: Bool { !pendingRequests.isEmpty }
    var isQueueDemoRunning: Bool { queueDemoTask != nil }

    // MARK: - Sessions

    func startSession() {
        guard let agent = agents.first(where: { !startedIDs.contains($0.sessionID) }) else { return }

        startedIDs.append(agent.sessionID)
        emit(.sessionStarted, from: agent)
        emit(.turnStarted, from: agent, turnID: newID())
    }

    func endNewestSession() {
        guard let sessionID = startedIDs.popLast() else { return }
        cancelQueueDemo()

        // The reducer expires this session's pending requests itself, so the
        // simulator only has to stop offering to answer them.
        pendingRequests.removeAll { $0.sessionID == sessionID }
        store.apply(AgentEvent(sessionID: sessionID, kind: .sessionEnded, occurredAt: .now))
    }

    // MARK: - Attention

    func requestApproval(expiresIn lifetime: TimeInterval? = nil) {
        requestApproval(from: nextTarget(), expiresIn: lifetime)
    }

    private func requestApproval(from agent: Agent, expiresIn lifetime: TimeInterval? = nil) {
        let turnID = newID()
        let toolCallID = newID()

        emit(
            .attentionRequested,
            from: agent,
            turnID: turnID,
            toolCallID: toolCallID,
            // Title, summary and action never reach the collapsed island — it
            // builds its own wording — but the expanded island will show them,
            // so they are here to be realistic rather than empty.
            attention: AttentionPayload(
                kind: .approval,
                title: "Run a command",
                summary: "npm test",
                action: ProviderAction(toolName: "Bash", displayDetail: "npm test"),
                expiresAt: lifetime.map { Date.now.addingTimeInterval($0) }
            )
        )

        pendingRequests.append(Request(sessionID: agent.sessionID, turnID: turnID, toolCallID: toolCallID))
    }

    func requestInput() {
        let agent = nextTarget()
        let turnID = newID()

        emit(
            .attentionRequested,
            from: agent,
            turnID: turnID,
            attention: AttentionPayload(
                kind: .input,
                title: "Needs an answer",
                summary: "Which database should this use?"
            )
        )

        pendingRequests.append(Request(sessionID: agent.sessionID, turnID: turnID, toolCallID: nil))
    }

    func resolveNewestRequest() {
        guard let request = pendingRequests.last else { return }
        resolve(request)
    }

    private func resolve(_ request: Request) {
        guard let index = pendingRequests.firstIndex(of: request) else { return }
        pendingRequests.remove(at: index)

        store.apply(
            AgentEvent(
                sessionID: request.sessionID,
                kind: .attentionResolved,
                occurredAt: .now,
                turnID: request.turnID,
                toolCallID: request.toolCallID
            )
        )
    }

    func reportFailure() {
        let agent = nextTarget()

        emit(
            .turnFailed,
            from: agent,
            turnID: newID(),
            attention: AttentionPayload(
                kind: .problem,
                title: "Command failed",
                summary: "exited with status 1"
            )
        )
    }

    /// A session Kajo suspects has died. There is no event kind for this because
    /// the real one will come from the liveness monitor rather than a provider;
    /// a failure marked as a guess is the closest the current event set gets, and
    /// it produces exactly the item the island has to draw more quietly.
    func reportStall() {
        let agent = nextTarget()

        emit(
            .turnFailed,
            from: agent,
            turnID: newID(),
            attention: AttentionPayload(
                kind: .problem,
                title: "No output for 12 minutes",
                confidence: .inferred
            )
        )
    }

    /// Sends no payload, so the reducer's own defaults get exercised rather than
    /// only the path where a provider says something useful.
    func completeTurn() {
        emit(.turnCompleted, from: nextTarget(), turnID: newID())
    }

    func reset() {
        cancelQueueDemo()
        startedIDs = []
        pendingRequests = []
        cursor = 0
        store.reset()
    }

    // MARK: - Timed queue demo

    /// Start from a known queue, leaving time to hover before each update.
    /// The two problems begin as guesses; confirming the newer one makes its
    /// priority change visible when the card is closed and reopened.
    func runQueueDemo() {
        reset()
        for _ in agents { startSession() }
        requestInput()
        guard let originalRequest = pendingRequests.last else { return }

        let olderAgent = agents[1]
        let newerAgent = agents[2]
        let newerTurnID = newID()
        let now = Date.now
        let stalled = AttentionPayload(
            kind: .problem,
            title: "No output recently",
            confidence: .inferred
        )

        // Explicit ages keep their initial order independent of clock precision.
        emit(.turnFailed, from: olderAgent, turnID: newID(), attention: stalled,
             occurredAt: now.addingTimeInterval(-2))
        emit(.turnFailed, from: newerAgent, turnID: newerTurnID, attention: stalled,
             occurredAt: now.addingTimeInterval(-1))

        queueDemoTask = Task { [weak self] in
            do {
                try await Task.sleep(for: Self.queueDemoStepDelay)
                try Task.checkCancellation()
                self?.emit(
                    .turnFailed,
                    from: newerAgent,
                    turnID: newerTurnID,
                    attention: AttentionPayload(
                        kind: .problem,
                        title: "Command failed",
                        summary: "Tests exited with status 1"
                    )
                )

                try await Task.sleep(for: Self.queueDemoStepDelay)
                try Task.checkCancellation()
                self?.requestApproval(from: olderAgent)

                try await Task.sleep(for: Self.queueDemoStepDelay)
                try Task.checkCancellation()
                self?.resolve(originalRequest)
                self?.queueDemoTask = nil
            } catch {
                // Reset/restart already clears the handle. A cancelled old task
                // must not clear a newer demo's handle or emit another event.
                return
            }
        }
    }

    private func cancelQueueDemo() {
        queueDemoTask?.cancel()
        queueDemoTask = nil
    }

    // MARK: - Plumbing

    /// The next running session, or a freshly started one when nothing is
    /// running — an attention item belonging to no session is a state a provider
    /// can produce but not a useful one to demonstrate.
    private func nextTarget() -> Agent {
        if startedIDs.isEmpty { startSession() }

        let live = agents.filter { startedIDs.contains($0.sessionID) }
        defer { cursor += 1 }
        return live[cursor % live.count]
    }

    private func emit(
        _ kind: AgentEventKind,
        from agent: Agent,
        turnID: String? = nil,
        toolCallID: String? = nil,
        attention: AttentionPayload? = nil,
        occurredAt: Date = .now
    ) {
        store.apply(
            AgentEvent(
                sessionID: agent.sessionID,
                kind: kind,
                occurredAt: occurredAt,
                turnID: turnID,
                toolCallID: toolCallID,
                project: agent.project,
                attention: attention
            )
        )
    }

    private func newID() -> String { UUID().uuidString }
}
