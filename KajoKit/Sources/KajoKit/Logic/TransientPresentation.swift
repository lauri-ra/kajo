import Foundation

/// Automatic delivery is independent of the reducer and the durable queue.
/// All clocks are supplied by the owner, including animation completion time.
public struct TransientPresentation: Equatable, Sendable {
    public enum Phase: Sendable { case absent, entering, notifying, lip, expanded, exiting }

    /// Shared with the app's animation stages so readable holds start only
    /// after the slower entrance finishes. Does not scale holds or hover delays.
    public static let motionDurationScale = 1.25
    public static let entranceDuration: TimeInterval = 0.36 * motionDurationScale
    public static let retreatDuration: TimeInterval = 0.32 * motionDurationScale
    public static let quietDuration: TimeInterval = 2

    public private(set) var phase: Phase = .absent
    public private(set) var phaseStartedAt: Date?
    public private(set) var leader: NotificationCandidate?
    public private(set) var headline: CollapsedState = .idle
    public private(set) var holdDeadline: Date?
    public private(set) var quietUntil: Date?

    private var transitionDeadline: Date?
    private var readableSince: Date?
    private var longestHold: TimeInterval = 0
    private var currentHold: TimeInterval = 0
    private var pausedAt: Date?
    private var passiveIDs: Set<String> = []
    private var queuedArrivals: Set<String> = []
    private var cappedRetreat = false

    public init() {}

    public var needsClock: Bool { phase == .entering || phase == .notifying || phase == .exiting || quietUntil != nil }

    public mutating func update(
        snapshot: NotificationSnapshot,
        arrivals: Set<String> = [],
        preferences: NotificationPreferences,
        now: Date,
        motionDuration: TimeInterval = Self.entranceDuration
    ) {
        guard phase != .expanded && phase != .lip else { return }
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
        let allowedIDs = Set(unblocked.map(\.id))
        let freshIDs = arrivals.intersection(allowedIDs)
        // Muting or preempting a passive item consumes it, including one already
        // shown before a blocker arrived. Quiet-time arrivals are filtered at
        // receipt, so enabling a category later cannot replay that backlog.
        passiveIDs.formIntersection(allowedIDs)
        queuedArrivals.formIntersection(allowedIDs)

        if phase == .exiting, let end = transitionDeadline, now >= end {
            phase = .absent
            phaseStartedAt = now
            leader = nil
            passiveIDs = []
            if cappedRetreat { quietUntil = end.addingTimeInterval(Self.quietDuration) }
        }
        if phase == .exiting && cappedRetreat || quietUntil != nil {
            queuedArrivals.formUnion(freshIDs)
            guard let quietUntil, now >= quietUntil else { return }
            self.quietUntil = nil
        }
        let incoming = freshIDs.union(queuedArrivals)
        queuedArrivals = []
        // Passive arrivals blocked at receipt are consumed, not saved for later
        // resurrection when an approval resolves.
        let admitted = unblocked.filter { incoming.contains($0.id) }
        passiveIDs.formUnion(admitted.filter { !$0.category.isBlocked }.map(\.id))
        let competing = eligible.filter { $0.category.isBlocked || passiveIDs.contains($0.id) }

        if phase == .absent || phase == .exiting {
            guard !admitted.isEmpty, let best = competing.first else { return }
            begin(best, now: now, preferences: preferences, motionDuration: motionDuration,
                  continuing: phase == .exiting)
        } else {
            // Changes in priority alone never take over an appearance. A new
            // arrival can preempt it; resolution can choose a surviving leader.
            let surviving = competing.first { $0.id == leader?.id && $0.category == leader?.category }
            let best = competing.first
            let preempts = !admitted.isEmpty && best.map { candidate in
                leader.map { preferences.rank(of: candidate.category) < preferences.rank(of: $0.category) } ?? true
            } == true
            guard let next = preempts ? best : (surviving ?? best) else {
                retreat(now: now, capped: false)
                return
            }
            if next.category != leader?.category {
                longestHold = max(longestHold, preferences.hold(for: next.category))
            }
            if preempts {
                currentHold = preferences.hold(for: next.category)
                longestHold = max(longestHold, currentHold)
                if phase == .notifying {
                    holdDeadline = min(now.addingTimeInterval(currentHold), capDeadline ?? .distantFuture)
                    if pausedAt != nil { pausedAt = now }
                }
            }
            leader = next
        }

        if phase == .entering, let end = transitionDeadline, now >= end {
            phase = .notifying
            phaseStartedAt = end
            if readableSince == nil { readableSince = end }
            holdDeadline = min(end.addingTimeInterval(currentHold), capDeadline ?? .distantFuture)
            if pausedAt != nil { pausedAt = end }
        }
        if let leader {
            headline = leader.headline
            if case .attention(let text, _, let confidence) = headline {
                let count = eligible.count { $0.category.isBlocked }
                headline = .attention(headline: text, overflow: max(0, count - 1), confidence: confidence)
            }
        }
        if phase == .notifying, pausedAt == nil, let deadline = holdDeadline, now >= deadline {
            retreat(now: now, capped: capDeadline.map { now >= $0 } ?? false)
        }
    }

    public mutating func setHovered(_ hovered: Bool, now: Date) {
        guard phase == .entering || phase == .notifying else { return }
        if hovered, pausedAt == nil { pausedAt = now }
        if !hovered, let pausedAt {
            let pause = now.timeIntervalSince(pausedAt)
            holdDeadline = holdDeadline?.addingTimeInterval(pause)
            readableSince = readableSince?.addingTimeInterval(pause)
            self.pausedAt = nil
        }
    }

    public mutating func openQueue(now: Date) {
        phase = .expanded
        phaseStartedAt = now
        holdDeadline = nil
        pausedAt = nil
        quietUntil = nil
        queuedArrivals = []
    }

    public mutating func showLip(now: Date) {
        // Manual recovery owns the surface until it closes. Arrivals still
        // update the domain queue, but never animate over the lip.
        openQueue(now: now)
        phase = .lip
    }

    public mutating func closeQueue(now: Date) {
        guard phase == .expanded || phase == .lip else { return }
        // Inspecting consumes the current notification, even if still pending.
        readableSince = nil
        retreat(now: now, capped: false)
    }

    /// Display changes and wake cancel motion without replaying existing data.
    public mutating func cancel() { self = Self() }

    private var capDeadline: Date? { readableSince?.addingTimeInterval(2 * longestHold) }

    private mutating func begin(
        _ candidate: NotificationCandidate, now: Date, preferences: NotificationPreferences,
        motionDuration: TimeInterval, continuing: Bool
    ) {
        if !continuing { readableSince = nil; longestHold = 0 }
        currentHold = preferences.hold(for: candidate.category)
        longestHold = max(longestHold, currentHold)
        leader = candidate
        phase = .entering
        phaseStartedAt = now
        transitionDeadline = now.addingTimeInterval(motionDuration)
        holdDeadline = nil
        pausedAt = nil
        cappedRetreat = false
    }

    private mutating func retreat(now: Date, capped: Bool) {
        phase = .exiting
        phaseStartedAt = now
        transitionDeadline = now.addingTimeInterval(Self.retreatDuration)
        holdDeadline = nil
        pausedAt = nil
        cappedRetreat = capped
        passiveIDs = []
    }
}
