import Foundation

/// Decides what the island shows, and in what order.
///
/// Pure functions with no stored state, so the same inputs at the same instant
/// always give the same answer. `now` is always a parameter and never read from
/// the system clock, which is the only reason expiry is testable at all.
public enum PriorityResolver {

    // MARK: - Public entry points

    /// Groups everything waiting into the four sections of the expanded island.
    ///
    /// Sections always come back in the same relative order, and empty ones are
    /// omitted so a heading never appears above nothing.
    public static func buckets(
        items: [AttentionItem],
        sessions: [AgentSession],
        now: Date
    ) -> [AttentionBucket] {
        let names = projectNames(for: sessions)
        let waiting = sortedByPriority(stillWaiting(items, at: now))

        // Appending in sorted order means each section inherits the global sort.
        var rows: [AttentionBucket.Kind: [AttentionRow]] = [:]
        for item in waiting {
            let row = AttentionRow(
                item: item,
                projectName: projectName(for: item.sessionID, in: names)
            )
            rows[section(for: rank(of: item)), default: []].append(row)
        }

        let background = backgroundSessions(sessions)

        var result: [AttentionBucket] = []
        if let needsYou = rows[.needsYou] { result.append(.needsYou(needsYou)) }
        if let problems = rows[.problems] { result.append(.problems(problems)) }
        if let review = rows[.readyForReview] { result.append(.readyForReview(review)) }
        if !background.isEmpty { result.append(.background(background)) }
        return result
    }

    /// Reduces everything down to the one thing the collapsed island shows.
    ///
    /// The order of the checks below is the policy: anything waiting on a person
    /// outranks anything merely finished, which outranks a count of working
    /// agents.
    public static func collapsed(
        items: [AttentionItem],
        sessions: [AgentSession],
        now: Date
    ) -> CollapsedState {
        // Older completions yield the ambient surface but remain in the expanded
        // review queue. This is a presentation limit, not an item expiry.
        let visible = stillWaiting(items, at: now).filter { item in
            item.kind != .readyForReview
                || now.timeIntervalSince(item.createdAt) < EventReducer.completionVisibilityDuration
        }
        let waiting = sortedByPriority(visible)

        guard let leader = waiting.first else {
            let working = sessions.count { $0.phase.isWorking }
            return working == 0 ? .idle : .active(count: working)
        }

        let name = projectName(
            for: leader.sessionID,
            in: projectNames(for: sessions)
        )

        if leader.kind == .readyForReview {
            return .completion(text: completionText(projectName: name))
        }

        // Completions are excluded for the same reason they never become the
        // headline: "+3" beside an approval must mean three more blocked things,
        // not three turns that quietly finished. The leader is in this set too,
        // hence the subtraction.
        let alsoBlocked = waiting.count { $0.kind != .readyForReview } - 1

        return .attention(
            headline: headline(for: leader, projectName: name),
            overflow: alsoBlocked,
            confidence: leader.confidence
        )
    }

    // MARK: - Priority

    /// Problems take precedence over passive completions. Confirmed failures
    /// come before inferred problems, whose wording and confidence stay tentative.
    /// Running sessions are not attention items and form the background section.
    private enum Rank: Int {
        case pendingApproval = 1
        case pendingInput = 2
        case confirmedProblem = 3
        case inferredProblem = 4
        case unseenCompletion = 5
    }

    private static func rank(of item: AttentionItem) -> Rank {
        switch (item.kind, item.confidence) {
        case (.approval, _): .pendingApproval
        case (.input, _): .pendingInput
        case (.problem, .providerConfirmed): .confirmedProblem
        case (.problem, .inferred): .inferredProblem
        case (.readyForReview, _): .unseenCompletion
        }
    }

    /// Which section a rank is drawn in. Both problem ranks share *Problems*: grouping
    /// and priority are separate questions, so both appear under one heading with
    /// the confirmed one listed first.
    private static func section(for rank: Rank) -> AttentionBucket.Kind {
        switch rank {
        case .pendingApproval, .pendingInput: .needsYou
        case .confirmedProblem, .inferredProblem: .problems
        case .unseenCompletion: .readyForReview
        }
    }

    /// Rank, then oldest first, then identifier. Oldest first stops a forgotten
    /// request being pushed down forever by newer activity. The identifier
    /// tie-break is not decoration: `sorted` promises nothing about equal
    /// elements, so without it two same-instant items could swap places between
    /// recomputations, moving rows under the pointer.
    private static func sortedByPriority(_ items: [AttentionItem]) -> [AttentionItem] {
        items.sorted { lhs, rhs in
            let left = rank(of: lhs).rawValue
            let right = rank(of: rhs).rawValue
            if left != right { return left < right }
            if lhs.createdAt != rhs.createdAt { return lhs.createdAt < rhs.createdAt }
            return lhs.id < rhs.id
        }
    }

    // MARK: - Filtering

    /// The items that genuinely still need someone. An item past its deadline is
    /// dropped even when its stored status still says pending, because whatever
    /// flips that status runs on a timer and the island must be right between
    /// ticks.
    private static func stillWaiting(_ items: [AttentionItem], at now: Date) -> [AttentionItem] {
        items.filter { item in
            guard item.status == .pending else { return false }
            guard let expiresAt = item.expiresAt else { return true }
            return expiresAt > now
        }
    }

    /// Live sessions only. `stale` is excluded on purpose: a session believed
    /// dead reaches the island as an inferred problem item raised by the liveness
    /// monitor, and listing it here as well would show it twice.
    private static func backgroundSessions(_ sessions: [AgentSession]) -> [AgentSession] {
        sessions
            .filter { $0.phase.isLive }
            .sorted { lhs, rhs in
                if lhs.startedAt != rhs.startedAt { return lhs.startedAt < rhs.startedAt }
                return sortKey(lhs.id) < sortKey(rhs.id)
            }
    }

    /// Start time alone is not a total order — two agents launched by one script
    /// can share a timestamp — so identity breaks the tie.
    private static func sortKey(_ id: AgentSessionID) -> String {
        id.provider.rawValue + ":" + id.providerSessionID
    }

    // MARK: - Naming

    /// Resolves every name once rather than once per row. `uniquingKeysWith`
    /// avoids the initialiser that traps on duplicate keys: a malformed store is
    /// not worth terminating the app over.
    private static func projectNames(for sessions: [AgentSession]) -> [AgentSessionID: String] {
        Dictionary(
            sessions.map { ($0.id, $0.project.displayName(for: $0.id)) },
            uniquingKeysWith: { first, _ in first }
        )
    }

    /// A name even when the session is unknown. Items outlive sessions, and the
    /// naming ladder's last rung always yields something, so no row is blank.
    private static func projectName(
        for sessionID: AgentSessionID,
        in names: [AgentSessionID: String]
    ) -> String {
        names[sessionID] ?? ProjectIdentity().displayName(for: sessionID)
    }

    // MARK: - Collapsed wording

    /// The complete vocabulary of the collapsed island. Every phrase is a project
    /// name plus a constant, so there is no code path from provider text to here
    /// — nothing to sanitise, and nothing to forget to sanitise. Confirmed and
    /// inferred problems are worded differently because someone reading quickly
    /// reads the words, not the colour.
    private static func headline(for item: AttentionItem, projectName: String) -> String {
        switch (item.kind, item.confidence) {
        case (.approval, _): "\(projectName) needs approval"
        case (.input, _): "\(projectName) needs input"
        case (.problem, .providerConfirmed): "\(projectName) failed"
        case (.problem, .inferred): "\(projectName) may have stopped"
        case (.readyForReview, _): completionText(projectName: projectName)
        }
    }

    private static func completionText(projectName: String) -> String {
        "\(projectName) ready"
    }
}

private extension SessionPhase {
    /// Whether the process is believed to still exist. Kept off `SessionPhase`
    /// itself because where to draw this line is a decision about what the island
    /// lists, not a fact about the phases.
    var isLive: Bool {
        switch self {
        case .starting, .running, .idle, .unknown: true
        case .ended, .stale: false
        }
    }

    /// Whether the agent is believed to be doing something. Narrower than
    /// `isLive` for honesty: the island says "active", and a session waiting for
    /// its next prompt is not. Idle and unknown sessions still get background
    /// rows under their real phase.
    var isWorking: Bool {
        switch self {
        case .starting, .running: true
        case .idle, .unknown, .ended, .stale: false
        }
    }
}
