import Foundation

// The event type below is Kajo's own shape, not a provider's. Checked against
// real Claude Code payloads it needed no change: `turnID` is `prompt_id`,
// `toolCallID` is `tool_use_id`, and every captured event maps onto one
// `AgentEventKind`. The one thing no provider supplies is `occurredAt`, because
// no payload carries a timestamp, so it is stamped on receipt. Which payloads
// become events at all is ingest's decision — a subagent's tool call, and a stop
// that leaves work running, are filtered out before an event exists.

/// Something a provider reported.
public struct AgentEvent: Sendable, Equatable {
    public let sessionID: AgentSessionID
    public let kind: AgentEventKind

    /// When the event happened, as opposed to when it reached the reducer.
    /// Claude Code sends no timestamp, so for it this is the hook's own receipt
    /// time and the two differ only by queueing delay inside Kajo.
    public let occurredAt: Date

    /// Identifies one request-and-response turn. Load-bearing: it is what makes
    /// the several signals fired for one finished turn collapse into one item.
    public let turnID: String?

    /// Identifies one tool call, so two approvals in a single turn stay apart.
    /// Claude Code omits it from the approval payload itself, so ingest has to
    /// recover it from the tool call that immediately preceded the approval.
    public let toolCallID: String?

    public let project: ProjectIdentity?
    public let capabilities: ProviderCapabilities?
    public let activity: ActivitySummary?

    /// What to show. Read on `attentionRequested`, and consulted for wording on
    /// `turnCompleted` and `turnFailed`.
    public let attention: AttentionPayload?

    /// Where the session runs, if known.
    public let locator: SessionLocator?

    public init(
        sessionID: AgentSessionID,
        kind: AgentEventKind,
        occurredAt: Date,
        turnID: String? = nil,
        toolCallID: String? = nil,
        project: ProjectIdentity? = nil,
        capabilities: ProviderCapabilities? = nil,
        activity: ActivitySummary? = nil,
        attention: AttentionPayload? = nil,
        locator: SessionLocator? = nil
    ) {
        self.sessionID = sessionID
        self.kind = kind
        self.occurredAt = occurredAt
        self.turnID = turnID
        self.toolCallID = toolCallID
        self.project = project
        self.capabilities = capabilities
        self.activity = activity
        self.attention = attention
        self.locator = locator
    }
}

/// The kinds of thing a provider reports. Several provider signals map onto one
/// of these — three separate completion notifications all arrive as
/// `turnCompleted`, which is what lets the reducer collapse them.
public enum AgentEventKind: String, Sendable, CaseIterable {
    case sessionStarted
    case turnStarted
    case activityStarted
    case activityFinished
    case attentionRequested
    case attentionResolved
    case turnCompleted
    case turnFailed

    /// Stopped by the user, who therefore needs no telling.
    case turnInterrupted
    case sessionEnded
}

/// The content of an attention item, before it has an identifier or a place in
/// the queue. The reducer supplies both.
public struct AttentionPayload: Sendable, Equatable {
    public let kind: AttentionKind
    public let title: String
    public let summary: String?
    public let action: ProviderAction?
    public let confidence: SignalConfidence
    public let expiresAt: Date?

    public init(
        kind: AttentionKind,
        title: String,
        summary: String? = nil,
        action: ProviderAction? = nil,
        confidence: SignalConfidence = .providerConfirmed,
        expiresAt: Date? = nil
    ) {
        self.kind = kind
        self.title = title
        self.summary = summary
        self.action = action
        self.confidence = confidence
        self.expiresAt = expiresAt
    }
}

/// Folds a stream of provider events into the current picture of the world.
///
/// Pure for the same reason the resolver is: collapsing duplicate signals and
/// refusing to revive resolved things is the bug-prone part, and as a function
/// it is testable with an array literal rather than a socket and a live agent.
public enum EventReducer {

    /// How long an unanswered approval or question stays in the queue. A guess,
    /// to be revised once Kajo has watched real sessions.
    public static let requestLifetime: TimeInterval = 10 * 60

    /// How long a completion can occupy the collapsed island. It is never listed in
    /// the expanded one.
    public static let completionVisibilityDuration: TimeInterval = 5 * 60

    /// Applies one event. This is the entry point the app uses, since events
    /// arrive one at a time.
    ///
    /// `now` is receipt time, distinct from the event's own `occurredAt`, and is
    /// a parameter for the same reason as everywhere else in this package.
    public static func apply(_ event: AgentEvent, to state: AgentState, now: Date) -> AgentState {
        var state = state

        // A session Kajo never saw start is still a real session — it may have
        // been running before launch. Recording it as `unknown` is honest;
        // dropping the event would hide a live agent.
        var session = state.session(event.sessionID) ?? AgentSession(
            id: event.sessionID,
            phase: .unknown,
            project: event.project ?? ProjectIdentity(),
            startedAt: event.occurredAt,
            lastActivityAt: now
        )

        // Events can arrive out of order. Anything that happened before a session
        // finished cannot tell us the session is alive again.
        if let endedAt = session.endedAt, event.occurredAt <= endedAt { return state }

        session.lastActivityAt = now
        if let project = event.project { session.project = project }
        if let locator = event.locator { session.locator = locator }
        if let capabilities = event.capabilities { session.capabilities = capabilities }

        switch event.kind {
        case .sessionStarted:
            session.phase = .starting
            session.endedAt = nil

        case .turnStarted:
            session.phase = .running
            state = settleEarlierTurns(before: event, in: state, now: now)

        case .activityStarted:
            session.phase = .running
            session.currentActivity = event.activity

        case .activityFinished:
            session.currentActivity = nil

        case .attentionRequested:
            // Without a payload there is no way to tell a permission prompt from
            // a question, so the weaker claim is made rather than dropping a
            // blocked agent entirely.
            state = raise(
                normalized(
                    event.attention,
                    kind: event.attention?.kind ?? .input,
                    fallbackTitle: "Waiting for you",
                    occurredAt: event.occurredAt
                ),
                for: event,
                in: state
            )

        case .attentionResolved:
            state = resolveRequests(for: event, in: state, now: now)

        case .turnCompleted:
            session.phase = .idle
            session.currentActivity = nil
            state = raise(
                normalized(
                    event.attention,
                    kind: .readyForReview,
                    fallbackTitle: "Finished",
                    occurredAt: event.occurredAt
                ),
                for: event,
                in: state
            )

        case .turnFailed:
            session.phase = .idle
            session.currentActivity = nil
            state = raise(
                normalized(
                    event.attention,
                    kind: .problem,
                    fallbackTitle: "Turn failed",
                    occurredAt: event.occurredAt
                ),
                for: event,
                in: state
            )

        case .turnInterrupted:
            session.phase = .idle
            session.currentActivity = nil

        case .sessionEnded:
            session.phase = .ended
            session.endedAt = event.occurredAt
            session.currentActivity = nil
            state = expirePendingRequests(for: event.sessionID, in: state, now: now)
        }

        state.put(session)
        return state
    }

    /// Replays a whole stream. A convenience for tests and for rebuilding state
    /// after a restart; the app applies events one at a time as they arrive.
    public static func reduce(
        _ events: [AgentEvent],
        into state: AgentState = AgentState(),
        now: Date
    ) -> AgentState {
        events.reduce(state) { apply($1, to: $0, now: now) }
    }

    // MARK: - Attention items

    /// Creates the item, or merges into the one already there.
    ///
    /// This is where three separate completion notifications become one row: all
    /// three compute the same identifier, so only the first inserts.
    private static func raise(
        _ payload: AttentionPayload,
        for event: AgentEvent,
        in state: AgentState
    ) -> AgentState {
        var state = state
        let id = AttentionItem.makeID(
            sessionID: event.sessionID,
            kind: payload.kind,
            discriminator: discriminator(for: payload.kind, event: event)
        )

        guard let existing = state.item(id) else {
            state.put(
                AttentionItem(
                    id: id,
                    sessionID: event.sessionID,
                    kind: payload.kind,
                    createdAt: event.occurredAt,
                    expiresAt: payload.expiresAt,
                    title: payload.title,
                    summary: payload.summary,
                    action: payload.action,
                    confidence: payload.confidence
                )
            )
            return state
        }

        // Something already answered or expired must not return to the queue,
        // however late a duplicate signal arrives.
        guard existing.status == .pending else { return state }

        state.put(merged(existing, with: payload))
        return state
    }

    /// Later signals fill gaps rather than overwrite. The first sighting sets the
    /// waiting time, and a guess may be upgraded to a fact but never the reverse.
    private static func merged(_ existing: AttentionItem, with payload: AttentionPayload) -> AttentionItem {
        AttentionItem(
            id: existing.id,
            sessionID: existing.sessionID,
            kind: existing.kind,
            status: existing.status,
            createdAt: existing.createdAt,
            resolvedAt: existing.resolvedAt,
            expiresAt: existing.expiresAt ?? payload.expiresAt,
            title: existing.title,
            summary: existing.summary ?? payload.summary,
            action: existing.action ?? payload.action,
            confidence: existing.confidence == .providerConfirmed ? .providerConfirmed : payload.confidence
        )
    }

    /// Marks whatever this event answers as handled. Both request kinds are
    /// checked because a provider need not distinguish a permission prompt from a
    /// question, and only pending items move.
    private static func resolveRequests(
        for event: AgentEvent,
        in state: AgentState,
        now: Date
    ) -> AgentState {
        var state = state
        for kind in [AttentionKind.approval, .input] {
            let id = AttentionItem.makeID(
                sessionID: event.sessionID,
                kind: kind,
                discriminator: discriminator(for: kind, event: event)
            )
            guard var item = state.item(id), item.status == .pending else { continue }
            item.status = .handled
            item.resolvedAt = now
            state.put(item)
        }
        return state
    }

    /// Prompting an agent again means its earlier results have been seen, so an old
    /// failure leaves the list and an old completion stops being announced. The turn being started is skipped, as
    /// follow-up work reports under the turn it belongs to.
    private static func settleEarlierTurns(
        before event: AgentEvent,
        in state: AgentState,
        now: Date
    ) -> AgentState {
        guard event.turnID != nil else { return state }
        var state = state
        for var item in state.items
        where item.sessionID == event.sessionID
            && item.status == .pending
            && (item.kind == .readyForReview || item.kind == .problem)
            && item.createdAt <= event.occurredAt {
            let current = AttentionItem.makeID(
                sessionID: event.sessionID,
                kind: item.kind,
                discriminator: discriminator(for: item.kind, event: event)
            )
            guard item.id != current else { continue }
            item.status = .handled
            item.resolvedAt = now
            state.put(item)
        }
        return state
    }

    /// A request nobody can answer any more is clutter, not attention. Finished
    /// turns survive, so a one-off run that exits at once is still announced.
    private static func expirePendingRequests(
        for sessionID: AgentSessionID,
        in state: AgentState,
        now: Date
    ) -> AgentState {
        var state = state
        for item in state.items
        where item.sessionID == sessionID
            && item.status == .pending
            && (item.kind == .approval || item.kind == .input) {
            var expired = item
            expired.status = .expired
            expired.resolvedAt = now
            state.put(expired)
        }
        return state
    }

    // MARK: - Identity and defaults

    /// What separates two items of one kind within a session. A turn can produce
    /// several approvals, so those key on the tool call; everything else is
    /// per-turn. The constant fallback gives one item per kind per session —
    /// coarse when a provider supplies neither identifier, but never a duplicate.
    private static func discriminator(for kind: AttentionKind, event: AgentEvent) -> String {
        switch kind {
        case .approval: event.toolCallID ?? event.turnID ?? "session"
        case .input, .readyForReview, .problem: event.turnID ?? "session"
        }
    }

    /// Providers do not always say anything on completion or failure, so a
    /// minimal payload stands in. The event kind decides the attention kind
    /// rather than a payload that might disagree with it.
    private static func normalized(
        _ supplied: AttentionPayload?,
        kind: AttentionKind,
        fallbackTitle: String,
        occurredAt: Date
    ) -> AttentionPayload {
        AttentionPayload(
            kind: kind,
            title: supplied?.title ?? fallbackTitle,
            summary: supplied?.summary,
            action: supplied?.action,
            confidence: supplied?.confidence ?? .providerConfirmed,
            expiresAt: supplied?.expiresAt ?? defaultExpiry(for: kind, from: occurredAt)
        )
    }

    /// Only a request gets a lifetime. Refusing an approval is an interrupt, so
    /// the provider sends nothing afterwards and nothing else would ever clear
    /// the item; a completion needs no answer, so it cannot go unanswered.
    private static func defaultExpiry(for kind: AttentionKind, from occurredAt: Date) -> Date? {
        switch kind {
        case .approval, .input: occurredAt.addingTimeInterval(requestLifetime)
        case .readyForReview, .problem: nil
        }
    }
}
