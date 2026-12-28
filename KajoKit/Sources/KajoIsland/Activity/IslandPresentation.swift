import Foundation

/// Decides what the island shows and when, for any set of activities.
///
/// A plain value: the owner supplies every time, sends changes in, and calls
/// `advance` at `nextDeadline`. It never needs a repeating timer.
public struct IslandPresentation: Equatable, Sendable {
    public enum Phase: Sendable { case absent, entering, compact, peek, expanded, exiting }

    public enum Content: Equatable, Sendable {
        case ongoing(ActivityID, OngoingContent)
        case alert(ActivityID, IslandAlert)

        public var activity: ActivityID {
            switch self {
            case .ongoing(let id, _), .alert(let id, _): id
            }
        }

        public var layout: CompactLayout {
            switch self {
            case .ongoing(_, let ongoing): ongoing.layout
            case .alert(_, let alert): alert.layout
            }
        }
    }

    public struct Expansion: Equatable, Sendable {
        public let activity: ActivityID

        /// The last known content, kept after the activity ends so that nothing
        /// moves under the pointer.
        public fileprivate(set) var content: ExpandedContent
        public fileprivate(set) var hasEnded = false
    }

    private struct WaitingAlert: Equatable, Sendable {
        let alert: IslandAlert
        let arrivedAt: Date
    }

    /// How long alerts pause after showing for too long without a break.
    public static let quietDuration: TimeInterval = 2

    public private(set) var phase: Phase = .absent
    public private(set) var phaseStartedAt: Date?

    /// The compact content, including while it retreats.
    public private(set) var content: Content?
    public private(set) var expansion: Expansion?
    public private(set) var holdDeadline: Date?
    public private(set) var quietUntil: Date?
    public private(set) var settings: ActivitySettings
    public private(set) var motion: IslandMotion

    private var ongoing: [ActivityID: OngoingContent] = [:]
    private var expandable: [ActivityID: ExpandedContent] = [:]
    private var waiting: [ActivityID: WaitingAlert] = [:]

    /// Activities that use the bubble when it is free, but never the island itself.
    private var bubbleOnly: Set<ActivityID> = []

    /// The ongoing activity the user picked over their usual order. Kept only while
    /// it lasts, or one click would quietly overrule Settings from then on.
    private var chosen: ActivityID?

    private var transitionDeadline: Date?
    private var isHovered = false
    private var pausedAt: Date?

    // One unbroken run of alerts, which may not hold the island open forever.
    private var runStartedAt: Date?
    private var runEndedAt: Date?
    private var longestHold: TimeInterval = 0

    public init(settings: ActivitySettings = ActivitySettings(), motion: IslandMotion = .standard) {
        self.settings = settings
        self.motion = motion
    }
}

// MARK: - Input from activities

extension IslandPresentation {

    /// Something new happened. May bring the island into view.
    public mutating func arrive(_ alert: IslandAlert, from id: ActivityID, now: Date) {
        advance(to: now)
        guard settings.isEnabled(id), !alert.isExpired(at: now), phase != .peek else { return }

        if phase == .expanded {
            // Whoever is already looking at this activity has seen it.
            if expansion?.activity != id { wait(alert, from: id, now: now) }
            return
        }

        if let (shownID, shown) = shownAlert, shownID == id {
            if alert.rank > shown.rank {
                show(alert, from: id, now: now)
            } else if alert.id == shown.id {
                content = .alert(id, alert)
                if alert.repeatExtendsHold { extendHold(for: alert, now: now) }
            }
        } else {
            wait(alert, from: id, now: now)
        }

        // The pause is for a run of events the user did not cause.
        if alert.urgency == .immediate { quietUntil = nil }
        guard quietUntil == nil, let next = nextWaiting(at: now) else { return }
        // One action of the user's follows another at once.
        if let (_, shown) = shownAlert, next.alert.urgency <= shown.urgency, next.alert.urgency != .immediate { return }
        show(next.alert, from: next.id, now: now)
    }

    /// The current alert reads differently, or another of the activity's items
    /// takes its place. Never brings the island into view or restarts a hold.
    public mutating func update(_ alert: IslandAlert, from id: ActivityID, now: Date) {
        advance(to: now)
        guard !alert.isExpired(at: now) else {
            withdrawAlert(from: id, now: now)
            return
        }
        if shownAlert?.id == id {
            content = .alert(id, alert)
        } else if let previous = waiting[id] {
            waiting[id] = WaitingAlert(alert: alert, arrivedAt: previous.arrivedAt)
        }
    }

    public mutating func withdrawAlert(from id: ActivityID, now: Date) {
        advance(to: now)
        waiting[id] = nil
        if shownAlert?.id == id { endAlert(now: now) }
    }

    /// Whether the activity's alert is showing or waiting to.
    public func hasAlert(from id: ActivityID) -> Bool { shownAlert?.id == id || waiting[id] != nil }

    /// Whether an alert would be seen at once, rather than wait behind an open view.
    public var canShowAlerts: Bool { phase != .expanded && phase != .peek }

    /// Pass nil when the content is no longer relevant.
    public mutating func setOngoing(_ value: OngoingContent?, for id: ActivityID, now: Date) {
        advance(to: now)
        ongoing[id] = value
        if value == nil, chosen == id { chosen = nil }
        refreshOngoing(now: now)
    }

    /// For something worth a glance beside other content, but not worth keeping the
    /// island on screen for by itself.
    public mutating func setBubble(_ isShown: Bool, for id: ActivityID, now: Date) {
        advance(to: now)
        if isShown { bubbleOnly.insert(id) } else { bubbleOnly.remove(id) }
    }

    /// Pass nil when the activity has nothing to expand.
    public mutating func setExpanded(_ value: ExpandedContent?, for id: ActivityID, now: Date) {
        advance(to: now)
        expandable[id] = value
        refreshExpansion()
    }
}

// MARK: - Input from the user and the system

extension IslandPresentation {

    public mutating func apply(_ settings: ActivitySettings, now: Date) {
        advance(to: now)
        // A new order is a newer choice than the one made by clicking.
        if settings.order != self.settings.order || chosen.map(settings.isEnabled) == false { chosen = nil }
        self.settings = settings
        waiting = waiting.filter { settings.isEnabled($0.key) }
        if let (id, _) = shownAlert, !settings.isEnabled(id) { endAlert(now: now) }
        refreshOngoing(now: now)
        refreshExpansion()
    }

    /// Takes effect at the next movement, leaving one in progress alone.
    public mutating func apply(_ motion: IslandMotion) { self.motion = motion }

    public mutating func setHovered(_ hovered: Bool, now: Date) {
        advance(to: now)
        guard hovered != isHovered else { return }
        isHovered = hovered
        guard shownAlert != nil else { return }
        if hovered { pausedAt = now } else { resume(now: now) }
    }

    /// The second ongoing activity, in a bubble of its own. Only while the island has
    /// settled on the first, so it separates from a finished island and merges back
    /// before an alert or an open view needs the room.
    public var bubble: ActivityID? {
        guard phase == .compact, case .ongoing(let main, _) = content else { return nil }
        return rankedOngoing.first { $0 != main }
            ?? bubbleOnly.filter { settings.isEnabled($0) && $0 != main }.sorted(by: inUserOrder).first
    }

    /// Swaps the bubble's activity with the one in the island, or opens it if it only
    /// has the bubble.
    public mutating func selectBubble(_ id: ActivityID, now: Date) {
        advance(to: now)
        guard bubble == id else { return }
        guard ongoing[id] != nil else {
            expand(id, now: now)
            return
        }
        chosen = id
        refreshOngoing(now: now)
    }

    /// What hovering opens. Nil when the content on screen has no expanded view,
    /// or when an empty island has nothing to offer.
    public var hoverTarget: ActivityID? {
        if let (_, alert) = shownAlert, !alert.expandsOnHover { return nil }
        if isCompactVisible, let id = content?.activity {
            return canExpand(id) ? id : nil
        }
        return expandable.filter { settings.isEnabled($0.key) && $0.value.expandsWhenIdle }
            .keys.sorted(by: inUserOrder).first
    }

    /// Activities worth switching to, plus the open one so it keeps its place.
    public var switcherActivities: [ActivityID] {
        var ids = Set(expandable.filter { settings.isEnabled($0.key) && $0.value.hasContent }.keys)
        if let open = expansion?.activity { ids.insert(open) }
        return ids.sorted(by: inUserOrder)
    }

    /// The size an activity opens to, or nil if it cannot.
    public func expandedSize(of id: ActivityID) -> CGSize? { canExpand(id) ? expandable[id]?.size : nil }

    /// What a swipe leads to. The ends do not wrap around, so repeating a swipe
    /// always ends up in the same place.
    public func switchTarget(_ direction: SwipeGate.Direction) -> ActivityID? {
        let ids = switcherActivities
        guard phase == .expanded, let open = expansion?.activity, let index = ids.firstIndex(of: open) else { return nil }
        let target = direction == .next ? index + 1 : index - 1
        return ids.indices.contains(target) ? ids[target] : nil
    }

    /// The edge hint shown before expanding, on a display without a notch.
    public mutating func showPeek(now: Date) {
        advance(to: now)
        guard phase == .absent || phase == .exiting, hoverTarget != nil else { return }
        clearAlerts()
        content = nil
        enter(.peek, now: now)
    }

    /// Also switches between activities while open.
    public mutating func expand(_ id: ActivityID, now: Date) {
        advance(to: now)
        guard canExpand(id), expansion?.activity != id, let target = expandable[id] else { return }
        if phase == .expanded {
            waiting[id] = nil
        } else {
            let others = waiting.filter { $0.key != id }
            clearAlerts()
            waiting = others
            content = nil
            enter(.expanded, now: now)
        }
        expansion = Expansion(activity: id, content: target)
    }

    /// Closes the small pill or the expanded view.
    public mutating func close(now: Date) {
        advance(to: now)
        guard phase == .expanded || phase == .peek else { return }
        expansion = nil
        // A click outside closes the view without reporting that hover ended.
        isHovered = false
        moveOn(now: now)
    }

    /// For waking and display changes: drops alerts and movement at once, and
    /// goes straight to whatever is still ongoing.
    public mutating func cancel(now: Date) {
        clearAlerts()
        expansion = nil
        content = bestOngoing
        enter(content == nil ? .absent : .compact, now: now)
    }
}

// MARK: - Time

extension IslandPresentation {

    /// When to call `advance` next, or nil if nothing will change by itself.
    public func nextDeadline(after now: Date) -> Date? {
        let stages: [TimeInterval] = switch phase {
        case .entering: [motion.widenDelay, motion.contentRevealDelay]
        case .exiting: [motion.retreatTravelDelay]
        case .absent, .compact, .peek, .expanded: []
        }
        let poses = stages.compactMap { phaseStartedAt?.addingTimeInterval($0) }.filter { $0 > now }
        return ([stateDeadline].compactMap { $0 } + poses).min()
    }

    /// Replays each missed deadline at its own time, so a late wake-up ends in
    /// the same state as a punctual one.
    public mutating func advance(to now: Date) {
        while let deadline = stateDeadline, deadline <= now {
            if deadline == transitionDeadline {
                finishTransition(at: deadline)
            } else if deadline == quietUntil {
                quietUntil = nil
                if let next = nextWaiting(at: deadline) { show(next.alert, from: next.id, now: deadline) }
                else { waiting = [:] }
            } else {
                endAlert(now: deadline)
            }
        }
        if let quietUntil, quietUntil <= now { self.quietUntil = nil }
    }

    private var stateDeadline: Date? {
        [
            transitionDeadline,
            pausedAt == nil ? holdDeadline : nil,
            shownAlert?.alert.expiresAt,
            waiting.isEmpty ? nil : quietUntil,
        ].compactMap { $0 }.min()
    }

    private mutating func finishTransition(at end: Date) {
        guard phase == .entering else {
            content = nil
            enter(.absent, now: end)
            return
        }
        enter(.compact, now: end)
        if let (_, alert) = shownAlert {
            if pausedAt != nil { pausedAt = end }
            startHold(for: alert, now: end)
        }
    }
}

// MARK: - Showing and ending

private extension IslandPresentation {

    var isCompactVisible: Bool { phase == .entering || phase == .compact }

    var shownAlert: (id: ActivityID, alert: IslandAlert)? {
        guard isCompactVisible, case .alert(let id, let alert) = content else { return nil }
        return (id, alert)
    }

    mutating func enter(_ next: Phase, now: Date) {
        phase = next
        phaseStartedAt = now
        transitionDeadline = switch next {
        case .entering: now.addingTimeInterval(motion.entrance)
        case .exiting: now.addingTimeInterval(motion.retreat)
        case .absent, .compact, .peek, .expanded: nil
        }
        // The pointer cannot already be on something that was not there. A stale
        // hover here would pause the next alert for good.
        if next != .compact { isHovered = false }
    }

    mutating func show(_ alert: IslandAlert, from id: ActivityID, now: Date) {
        waiting[id] = nil
        if alert.urgency == .immediate {
            if let (other, interrupted) = shownAlert, other != id, interrupted.urgency == .urgent {
                wait(interrupted, from: other, now: now)
            }
            runStartedAt = nil
            longestHold = 0
        } else if shownAlert == nil {
            // Coming straight back after a retreat still counts as one run.
            let continuesRun = runEndedAt.map { now < $0.addingTimeInterval(motion.retreat) } ?? false
            if !continuesRun { runStartedAt = nil; longestHold = 0 }
        }
        resume(now: now)
        holdDeadline = nil
        content = .alert(id, alert)
        if !isCompactVisible { enter(.entering, now: now) }
        if isHovered { pausedAt = now }
        if phase == .compact { startHold(for: alert, now: now) }
    }

    mutating func startHold(for alert: IslandAlert, now: Date) {
        let start = runStartedAt ?? now
        runStartedAt = start
        longestHold = max(longestHold, alert.hold)
        holdDeadline = min(now.addingTimeInterval(alert.hold), start.addingTimeInterval(2 * longestHold))
    }

    /// The user is causing the repeats, so the limit on one run restarts too.
    /// Otherwise volume feedback would vanish while the key is still pressed.
    mutating func extendHold(for alert: IslandAlert, now: Date) {
        guard phase == .compact else { return }
        resume(now: now)
        if isHovered { pausedAt = now }
        runStartedAt = nil
        startHold(for: alert, now: now)
    }

    mutating func resume(now: Date) {
        guard let pausedAt else { return }
        let pause = now.timeIntervalSince(pausedAt)
        holdDeadline = holdDeadline?.addingTimeInterval(pause)
        runStartedAt = runStartedAt?.addingTimeInterval(pause)
        self.pausedAt = nil
    }

    mutating func endAlert(now: Date) {
        resume(now: now)
        holdDeadline = nil
        if let runStartedAt {
            // Pause alerts rather than give the next one a cut-short turn.
            let next = nextUrgent(at: now)
            let limit = runStartedAt.addingTimeInterval(2 * max(longestHold, next?.alert.hold ?? 0))
            if now >= limit || next.map({ now.addingTimeInterval($0.alert.hold) > limit }) == true {
                self.runStartedAt = nil
                let retreat = bestOngoing == nil ? motion.retreat : 0
                quietUntil = now.addingTimeInterval(retreat + Self.quietDuration)
            }
        }
        runEndedAt = runStartedAt == nil ? nil : now
        moveOn(now: now)
    }

    /// An urgent alert nobody has seen gets its turn. A passive one is stale by
    /// now. After that come ongoing content and finally an empty island.
    mutating func moveOn(now: Date) {
        waiting = waiting.filter { $0.value.alert.urgency == .urgent }
        if quietUntil == nil, let next = nextUrgent(at: now) {
            if !isCompactVisible { enter(.compact, now: now) }
            show(next.alert, from: next.id, now: now)
        } else if let next = bestOngoing {
            content = next
            if !isCompactVisible { enter(.compact, now: now) }
        } else {
            enter(.exiting, now: now)
        }
    }

    mutating func clearAlerts() {
        waiting = [:]
        holdDeadline = nil
        quietUntil = nil
        pausedAt = nil
        runStartedAt = nil
        runEndedAt = nil
        longestHold = 0
    }
}

// MARK: - Choosing

private extension IslandPresentation {

    mutating func wait(_ alert: IslandAlert, from id: ActivityID, now: Date) {
        if let current = waiting[id], !current.alert.isExpired(at: now), current.alert.rank > alert.rank { return }
        waiting[id] = WaitingAlert(alert: alert, arrivedAt: now)
    }

    func nextWaiting(at now: Date) -> (id: ActivityID, alert: IslandAlert)? {
        waiting.filter { !$0.value.alert.isExpired(at: now) }.min { a, b in
            if a.value.alert.urgency != b.value.alert.urgency { return a.value.alert.urgency > b.value.alert.urgency }
            return isBefore(a.key, a.value.arrivedAt, b.key, b.value.arrivedAt)
        }.map { ($0.key, $0.value.alert) }
    }

    func nextUrgent(at now: Date) -> (id: ActivityID, alert: IslandAlert)? {
        nextWaiting(at: now).flatMap { $0.alert.urgency == .urgent ? $0 : nil }
    }

    var rankedOngoing: [ActivityID] {
        ongoing.filter { settings.isEnabled($0.key) }.sorted { a, b in
            if a.key == chosen || b.key == chosen { return a.key == chosen }
            return isBefore(a.key, a.value.startedAt, b.key, b.value.startedAt)
        }.map(\.key)
    }

    var bestOngoing: Content? {
        rankedOngoing.first.flatMap { id in ongoing[id].map { .ongoing(id, $0) } }
    }

    mutating func refreshOngoing(now: Date) {
        guard phase != .expanded, phase != .peek, shownAlert == nil else { return }
        if let best = bestOngoing {
            content = best
            if !isCompactVisible { enter(.entering, now: now) }
        } else if isCompactVisible {
            enter(.exiting, now: now)
        }
    }

    func canExpand(_ id: ActivityID) -> Bool { settings.isEnabled(id) && expandable[id] != nil }

    mutating func refreshExpansion() {
        guard var open = expansion else { return }
        open.hasEnded = !canExpand(open.activity)
        if !open.hasEnded, let latest = expandable[open.activity] { open.content = latest }
        expansion = open
    }

    func isBefore(_ a: ActivityID, _ aTime: Date, _ b: ActivityID, _ bTime: Date) -> Bool {
        settings.precedes(a, b) ?? (aTime == bTime ? a.rawValue < b.rawValue : aTime < bTime)
    }

    func inUserOrder(_ a: ActivityID, _ b: ActivityID) -> Bool {
        settings.precedes(a, b) ?? (a.rawValue < b.rawValue)
    }
}
