import Foundation

/// The one agent item worth interrupting for, in plain terms any presenter can use.
public struct AgentAlert: Equatable, Sendable {
    public let id: String

    /// The session to go to. Nil when the alert is not about a single one.
    public let sessionID: AgentSessionID?
    public let category: NotificationCategory

    /// Follows the user's category order. Higher is stronger.
    public let rank: Int
    public let hold: TimeInterval
    public let expiresAt: Date?
    public let headline: CollapsedState

    public var isUrgent: Bool { category.isBlocked }

    /// Whether the open list says more about this. Completions are never listed.
    public var isListed: Bool { category != .completion }
}

public enum AgentAlertChange: Equatable, Sendable {
    /// Something new happened that may interrupt.
    case arrive(AgentAlert)
    /// The current alert reads differently, or another item takes its place.
    case update(AgentAlert)
    case withdraw
}

/// Picks which agent item to alert about, using the user's categories and order.
/// Knows nothing about timing or how alerts are shown.
public struct AgentAlertNominator: Equatable, Sendable {
    private var leader: NotificationCandidate?

    /// Completions and activity that arrived unblocked during this appearance.
    private var passiveIDs: Set<String> = []

    public init() {}

    /// - Parameters:
    ///   - arrivals: Identities that are new since the last snapshot. Refreshes and settings edits pass none.
    ///   - isLive: Whether the last nominated alert is still showing or waiting to.
    public mutating func update(
        snapshot: NotificationSnapshot,
        arrivals: Set<String> = [],
        preferences: NotificationPreferences,
        isLive: Bool,
        now: Date
    ) -> AgentAlertChange? {
        if !isLive { leader = nil; passiveIDs = [] }

        let eligible = snapshot.candidates.filter {
            preferences.enabled.contains($0.category) && $0.isEligible(at: now)
        }.sorted { a, b in
            let left = preferences.rank(of: a.category), right = preferences.rank(of: b.category)
            if left != right { return left < right }
            if a.createdAt != b.createdAt { return a.createdAt < b.createdAt }
            return a.id < b.id
        }
        let unblocked = eligible.filter { candidate in
            candidate.category.isBlocked || !eligible.contains {
                $0.category.isBlocked && preferences.rank(of: $0.category) < preferences.rank(of: candidate.category)
            }
        }

        // Passive items that are blocked or muted on arrival are consumed, so
        // resolving the blocker later does not bring them back.
        let admitted = unblocked.filter { arrivals.contains($0.id) }
        passiveIDs.formIntersection(unblocked.map(\.id))
        passiveIDs.formUnion(admitted.filter { !$0.category.isBlocked }.map(\.id))

        let competing = eligible.filter { $0.category.isBlocked || passiveIDs.contains($0.id) }
        guard let best = competing.first else { return isLive ? .withdraw : nil }
        guard isLive || !admitted.isEmpty else { return nil }

        func alert(for candidate: NotificationCandidate) -> AgentAlert {
            AgentAlert(
                id: candidate.id,
                sessionID: candidate.sessionID,
                category: candidate.category,
                rank: NotificationCategory.allCases.count - preferences.rank(of: candidate.category),
                hold: preferences.hold(for: candidate.category),
                expiresAt: candidate.eligibleUntil,
                headline: Self.headline(for: candidate, among: eligible)
            )
        }

        // Priority alone never takes over an alert already showing. Only a new
        // arrival can.
        let outranks = leader.map { preferences.rank(of: best.category) < preferences.rank(of: $0.category) } ?? true
        if !admitted.isEmpty, outranks {
            leader = best
            return .arrive(alert(for: best))
        }
        let surviving = competing.first { $0.id == leader?.id && $0.category == leader?.category }
        let next = surviving ?? best
        leader = next
        return .update(alert(for: next))
    }

    /// Counts the other blocked items, whichever one is showing.
    private static func headline(for candidate: NotificationCandidate, among eligible: [NotificationCandidate]) -> CollapsedState {
        guard case .attention(let text, _, let confidence) = candidate.headline else { return candidate.headline }
        let blocked = eligible.count { $0.category.isBlocked }
        return .attention(headline: text, overflow: max(0, blocked - 1), confidence: confidence)
    }
}
