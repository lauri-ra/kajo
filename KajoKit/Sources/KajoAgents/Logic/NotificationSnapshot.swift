import Foundation

/// Normalized presentation input, never provider payloads. Activity uses the
/// session identity; its semantic change is detected separately from heartbeats.
public struct NotificationCandidate: Equatable, Sendable {
    public let id: String

    /// The one session this is about. Nil for activity, which counts them all.
    public let sessionID: AgentSessionID?
    public let category: NotificationCategory
    public let createdAt: Date
    public let eligibleUntil: Date?
    public let headline: CollapsedState
    public let activitySignature: String?

    public func isEligible(at now: Date) -> Bool {
        eligibleUntil.map { $0 > now } ?? true
    }
}

public struct NotificationSnapshot: Equatable, Sendable {
    public let candidates: [NotificationCandidate]

    public init(state: AgentState, now: Date) {
        candidates = Self.makeCandidates(state: state, now: now)
    }

    /// Call after reduction. Refreshes and preference edits pass no arrivals.
    public func arrivals(since previous: Self) -> Set<String> {
        let old = Dictionary(previous.candidates.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        return Set(candidates.compactMap { candidate in
            guard let prior = old[candidate.id] else { return candidate.id }
            return prior.category != candidate.category
                || prior.activitySignature != candidate.activitySignature ? candidate.id : nil
        })
    }

    private static func makeCandidates(state: AgentState, now: Date) -> [NotificationCandidate] {
        let sessions = Dictionary(state.sessions.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var result = state.items.compactMap { item -> NotificationCandidate? in
            guard item.status == .pending else { return nil }
            let category: NotificationCategory = switch (item.kind, item.confidence) {
            case (.approval, _): .approval
            case (.input, _): .input
            case (.problem, .providerConfirmed): .confirmedFailure
            case (.problem, .inferred): .inferredProblem
            case (.readyForReview, _): .completion
            }
            let completionLimit = item.createdAt.addingTimeInterval(EventReducer.completionVisibilityDuration)
            let until = category == .completion ? min(item.expiresAt ?? completionLimit, completionLimit) : item.expiresAt
            // Reuse the resolver's fixed vocabulary, with only this item so its
            // built-in priority does not override the notification preference.
            let headline = PriorityResolver.collapsed(items: [item], sessions: state.sessions, now: now)
            return NotificationCandidate(id: item.id, sessionID: item.sessionID, category: category, createdAt: item.createdAt,
                                         eligibleUntil: until, headline: headline, activitySignature: nil)
        }
        for session in sessions.values where session.phase == .running {
            let id = "activity:\(session.id.provider.rawValue):\(session.id.providerSessionID)"
            result.append(NotificationCandidate(
                id: id, sessionID: nil, category: .activity, createdAt: session.startedAt, eligibleUntil: nil,
                headline: .active(count: sessions.values.count { $0.phase == .running }),
                activitySignature: session.phase.rawValue + ":" + (session.currentActivity?.label ?? "")
            ))
        }
        return result.sorted { $0.id < $1.id }
    }
}
