import CoreGraphics

/// The strip that joins the bubble to the island's round end while they are close,
/// as between two drops of water. Its sides are arcs that touch both circles, so
/// the three read as one shape.
public struct BubbleNeck: Equatable, Sendable {
    public struct Circle: Equatable, Sendable {
        public let centre: CGPoint
        public let radius: CGFloat

        public init(centre: CGPoint, radius: CGFloat) {
            self.centre = centre
            self.radius = radius
        }
    }

    /// The circles whose arcs cut in from above and below. Down is positive.
    public let above: Circle
    public let below: Circle

    /// At the thinnest place.
    public let thickness: CGFloat

    /// Nil while one circle hides the other, and once they are far enough apart,
    /// which is before the bubble has settled.
    public init?(from end: Circle, to bubble: Circle) {
        let dx = bubble.centre.x - end.centre.x, dy = bubble.centre.y - end.centre.y
        let distance = (dx * dx + dy * dy).squareRoot()
        guard distance > abs(end.radius - bubble.radius) else { return nil }
        let gap = distance - end.radius - bubble.radius

        // Smaller arcs as they part make the strip thin out before it breaks.
        let radius = 14 * (1 - max(0, gap) / IslandLayout.bubbleGap)
        guard radius > 0 else { return nil }

        // Both arcs' centres are this far from the two circles they touch.
        let toEnd = end.radius + radius, toBubble = bubble.radius + radius
        let along = (distance * distance + toEnd * toEnd - toBubble * toBubble) / (2 * distance)
        let squared = toEnd * toEnd - along * along
        guard squared > radius * radius else { return nil }
        let across = squared.squareRoot()

        let x = dx / distance, y = dy / distance
        let foot = CGPoint(x: end.centre.x + along * x, y: end.centre.y + along * y)
        above = Circle(centre: CGPoint(x: foot.x + across * y, y: foot.y - across * x), radius: radius)
        below = Circle(centre: CGPoint(x: foot.x - across * y, y: foot.y + across * x), radius: radius)
        thickness = 2 * (across - radius)
    }
}
