import CoreGraphics
import Foundation

/// Names one feature, such as agents or music. The island never interprets it.
public struct ActivityID: RawRepresentable, Hashable, Codable, Sendable {
    public let rawValue: String

    public init(rawValue: String) { self.rawValue = rawValue }
}

/// Where compact content sits. Sizes are declared up front because click regions
/// are placed before anything is drawn.
public enum CompactLayout: Equatable, Sendable {
    case belowNotch(width: CGFloat, height: CGFloat)

    /// Both sides get the same width, so the island stays centred on the notch
    /// and never slides sideways. Without a notch there is nothing between them,
    /// and `pillWidth` is for content that needs another width there.
    case besideNotch(sideWidth: CGFloat, pillWidth: CGFloat? = nil)

    public var isBesideNotch: Bool {
        if case .besideNotch = self { true } else { false }
    }
}

/// A short appearance. An activity offers at most one at a time and decides for
/// itself which of its items deserves it.
public struct IslandAlert: Equatable, Sendable, Identifiable {
    /// Compared between activities. Immediate is for answering something the user
    /// just did, such as pressing a volume key. It interrupts anything, and an
    /// urgent alert it interrupted returns afterwards.
    public enum Urgency: Int, Comparable, Sendable {
        case passive, urgent, immediate

        public static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }
    }

    public let id: String
    public let urgency: Urgency

    /// Compared only with alerts from the same activity. Higher is stronger.
    public let rank: Int
    public let hold: TimeInterval
    public let expiresAt: Date?

    /// For feedback the user causes, such as volume. A burst of agent events
    /// must leave this off, or it could hold the island open.
    public let repeatExtendsHold: Bool

    /// Off when the expanded view has nothing to add. The alert then stays under
    /// the pointer, so it can be clicked instead of being replaced.
    public let expandsOnHover: Bool
    public let layout: CompactLayout

    public init(
        id: String,
        urgency: Urgency,
        rank: Int = 0,
        hold: TimeInterval,
        expiresAt: Date? = nil,
        repeatExtendsHold: Bool = false,
        expandsOnHover: Bool = true,
        layout: CompactLayout
    ) {
        self.id = id
        self.urgency = urgency
        self.rank = rank
        self.hold = hold
        self.expiresAt = expiresAt
        self.repeatExtendsHold = repeatExtendsHold
        self.expandsOnHover = expandsOnHover
        self.layout = layout
    }

    func isExpired(at now: Date) -> Bool { expiresAt.map { $0 <= now } ?? false }
}

/// Content that stays for as long as the activity offers it.
public struct OngoingContent: Equatable, Sendable {
    public let startedAt: Date
    public let layout: CompactLayout

    public init(startedAt: Date, layout: CompactLayout) {
        self.startedAt = startedAt
        self.layout = layout
    }
}

public struct ExpandedContent: Equatable, Sendable {
    public let size: CGSize

    /// Whether there is something worth switching to right now.
    public let hasContent: Bool

    /// Whether hovering an empty island may open this activity.
    public let expandsWhenIdle: Bool

    public init(size: CGSize, hasContent: Bool, expandsWhenIdle: Bool = false) {
        self.size = size
        self.hasContent = hasContent
        self.expandsWhenIdle = expandsWhenIdle
    }
}

/// The user's choices between activities. Choices within one belong to it.
public struct ActivitySettings: Equatable, Codable, Sendable {
    public var order: [ActivityID]
    public var disabled: Set<ActivityID>

    public init(order: [ActivityID] = [], disabled: Set<ActivityID> = []) {
        self.order = order
        self.disabled = disabled
    }

    public func isEnabled(_ id: ActivityID) -> Bool { !disabled.contains(id) }

    /// Adds activities the user has not seen before at the end, switched on
    /// unless listed as starting off.
    public func including(_ ids: [ActivityID], startingOff: Set<ActivityID> = []) -> Self {
        var result = self
        let new = ids.filter { !order.contains($0) }
        result.order += new
        result.disabled.formUnion(startingOff.intersection(new))
        return result
    }

    /// Moves within the listed activities. Any others keep their settings but
    /// go last, since the user cannot see where they are.
    public mutating func move(_ id: ActivityID, to index: Int, among listed: [ActivityID]) {
        var moved = listed.filter { $0 != id }
        moved.insert(id, at: min(max(0, index), moved.count))
        order = moved + order.filter { !moved.contains($0) }
    }

    /// Activities the user has not ordered come last, in a stable order.
    func precedes(_ a: ActivityID, _ b: ActivityID) -> Bool? {
        let left = order.firstIndex(of: a) ?? order.count
        let right = order.firstIndex(of: b) ?? order.count
        return left == right ? nil : left < right
    }
}
