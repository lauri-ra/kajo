import CoreGraphics

/// Where two open activities are while a swipe moves from one to the other. They lie
/// side by side like pages, and the island's size is between theirs.
public struct PageSwipe: Equatable, Sendable {
    /// Between the two pages.
    static let gap: CGFloat = 24

    /// How far a page can be pulled when there is none on that side.
    static let edgeLimit: CGFloat = 36

    public let from: ActivityID
    public let to: ActivityID?
    private let direction: SwipeGate.Direction
    private let fromSize: CGSize
    private let toSize: CGSize

    /// Positive to the right, as the fingers.
    private let travel: CGFloat

    /// - Parameters:
    ///   - to: The page the fingers bring in, or nil if there is none.
    ///   - direction: Which way the fingers went, which decides the side that page is on.
    public init(from: ActivityID, size fromSize: CGSize, to: (id: ActivityID, size: CGSize)?,
                direction: SwipeGate.Direction, travel: CGFloat) {
        self.from = from
        self.to = to?.id
        self.direction = direction
        self.fromSize = fromSize
        toSize = to?.size ?? fromSize
        guard to != nil else {
            // Gives way less and less, and never reaches the limit. It already resists,
            // so it needs no grip as well.
            let pull = abs(travel) / SwipeGate.grip / Self.edgeLimit
            self.travel = (travel < 0 ? -1 : 1) * Self.edgeLimit * (1 - 1 / (pull * 0.55 + 1))
            return
        }
        let distance = Self.distance(from: fromSize, to: toSize)
        self.travel = min(max(travel, -distance), distance)
    }

    /// How far the fingers move to bring one page to where the other was.
    public static func distance(from: CGSize, to: CGSize) -> CGFloat { (from.width + to.width) / 2 + gap }

    /// How far the fingers have to move for these two.
    public var distance: CGFloat { Self.distance(from: fromSize, to: toSize) }

    /// After letting go: all the way there, or back to the start.
    public func finished(switching: Bool) -> PageSwipe {
        PageSwipe(from: from, size: fromSize, to: to.map { ($0, toSize) }, direction: direction,
                  travel: switching ? -side * distance : 0)
    }

    /// The size the island opens to, between the two.
    public var size: CGSize {
        let progress = to == nil ? 0 : abs(travel) / distance
        return CGSize(width: fromSize.width + (toSize.width - fromSize.width) * progress,
                      height: fromSize.height + (toSize.height - fromSize.height) * progress)
    }

    /// How far each page is from the middle of the island.
    public var fromOffset: CGFloat { travel }

    public var toOffset: CGFloat { travel + side * distance }

    /// The next page waits on the right.
    private var side: CGFloat { direction == .next ? 1 : -1 }
}
