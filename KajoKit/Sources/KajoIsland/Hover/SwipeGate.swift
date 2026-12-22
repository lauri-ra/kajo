import CoreGraphics

/// Recognises one sideways two-finger swipe in a stream of scroll movements.
///
/// Scrolling a long list is never perfectly vertical, so the gesture commits to
/// a direction early and keeps it. One gesture switches at most once, however
/// far it travels; otherwise a long swipe would skip past activities.
public struct SwipeGate: Equatable, Sendable {
    public enum Direction: Equatable, Sendable { case previous, next }

    public enum Axis: Equatable, Sendable { case undecided, sideways, vertical }

    /// Movement needed before choosing an axis.
    static let slop: CGFloat = 6

    /// Movement needed to switch.
    static let distance: CGFloat = 40

    public private(set) var axis: Axis = .undecided
    private var travelled = CGSize.zero
    private var hasFired = false

    public init() {}

    /// Call when fingers start a new gesture.
    public mutating func begin() { self = Self() }

    /// Takes how far the fingers moved, with positive `x` to the right. Moving
    /// left brings in the next activity, as when turning a page.
    public mutating func move(by delta: CGSize) -> Direction? {
        travelled.width += delta.width
        travelled.height += delta.height
        if axis == .undecided, max(abs(travelled.width), abs(travelled.height)) >= Self.slop {
            axis = abs(travelled.width) > abs(travelled.height) ? .sideways : .vertical
        }
        guard axis == .sideways, !hasFired, abs(travelled.width) >= Self.distance else { return nil }
        hasFired = true
        return travelled.width < 0 ? .next : .previous
    }
}
