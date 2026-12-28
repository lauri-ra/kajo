import CoreGraphics
import Foundation

/// Follows one sideways two-finger swipe in a stream of scroll movements, and decides
/// at its end whether it switches activity.
///
/// Scrolling a long list is never perfectly vertical, so the gesture commits to
/// an axis early and keeps it.
public struct SwipeGate: Equatable, Sendable {
    public enum Direction: Equatable, Sendable { case previous, next }

    public enum Axis: Equatable, Sendable { case undecided, sideways, vertical }

    /// Movement needed before choosing an axis.
    static let slop: CGFloat = 6

    /// How far a page moves for each point scrolled. macOS speeds scrolling up, so at
    /// full measure a page runs ahead of the fingers and feels slippery.
    static let grip: CGFloat = 0.6

    /// The part of the way after which letting go finishes the switch.
    static let share: CGFloat = 0.4

    /// How fast, in points per second, the page must move as the fingers lift for a flick.
    static let flick: CGFloat = 450

    /// How far back the speed is measured. Fingers that rest before they lift have none.
    static let speedWindow: TimeInterval = 0.08

    private struct Step: Equatable, Sendable {
        let width: CGFloat
        let time: TimeInterval
    }

    public private(set) var axis: Axis = .undecided
    private var travelled = CGSize.zero
    private var recent: [Step] = []
    private var hasPassedPoint = false

    public init() {}

    /// Call when fingers start a new gesture.
    public mutating func begin() { self = Self() }

    /// Takes how far the fingers moved, with positive `x` to the right.
    public mutating func move(by delta: CGSize, at time: TimeInterval) {
        travelled.width += delta.width
        travelled.height += delta.height
        recent.removeAll { time - $0.time > Self.speedWindow }
        recent.append(Step(width: delta.width, time: time))
        if axis == .undecided, max(abs(travelled.width), abs(travelled.height)) >= Self.slop {
            axis = abs(travelled.width) > abs(travelled.height) ? .sideways : .vertical
        }
    }

    /// How far the fingers have moved the page, or zero while scrolling.
    public var travel: CGFloat { axis == .sideways ? travelled.width * Self.grip : 0 }

    /// Moving left brings in the next activity, as when turning a page.
    public var direction: Direction { travel < 0 ? .next : .previous }

    /// Whether letting go now finishes the switch. A flick counts however short it is,
    /// and one back towards the start always cancels.
    public func switches(over distance: CGFloat, at time: TimeInterval) -> Bool {
        guard axis == .sideways, travel != 0 else { return false }
        let moved = recent.filter { time - $0.time <= Self.speedWindow }.reduce(0) { $0 + $1.width }
        let speed = moved * Self.grip / Self.speedWindow
        if abs(speed) >= Self.flick { return (speed < 0) == (travel < 0) }
        return abs(travel) >= distance * Self.share
    }

    /// True once per gesture, when the fingers pass the point where letting go switches.
    public mutating func passesPoint(over distance: CGFloat) -> Bool {
        guard !hasPassedPoint, axis == .sideways, abs(travel) >= distance * Self.share else { return false }
        hasPassedPoint = true
        return true
    }
}
