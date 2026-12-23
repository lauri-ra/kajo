import CoreGraphics
import Foundation

/// How often to look where the pointer is, or nil to wait until it moves.
///
/// macOS reports movement over other apps, which costs nothing while the pointer
/// rests. It does not report movement over its own menu bar and Dock, so there
/// the only way to know is to look.
public struct PointerSampling: Equatable, Sendable {
    /// Quick enough for a hover that is about to open or close something.
    public static let deciding: TimeInterval = 0.03
    public static let watching: TimeInterval = 0.1

    /// How long to keep looking after a move. A quick flick can end in the menu
    /// bar with its last reported position far away.
    public static let linger: TimeInterval = 2

    /// How close to the top counts as near the island.
    public static let nearTop: CGFloat = 150

    private var point: CGPoint?
    private var movedAt: Date?

    public init() {}

    public mutating func pointerSeen(at point: CGPoint, now: Date) {
        guard point != self.point else { return }
        self.point = point
        movedAt = now
    }

    /// - Parameters:
    ///   - isDeciding: a hover has started or ended and its delay is running.
    ///   - isBusy: the island is open or pressed, so leaving it has to be noticed.
    ///   - screen: the screen the pointer is on. Only looked up when needed, since
    ///     this runs for every move of the pointer.
    ///   - visible: that screen without the menu bar and Dock.
    public func interval(isDeciding: Bool, isBusy: Bool,
                         screen: @autoclosure () -> CGRect?, visible: @autoclosure () -> CGRect?, now: Date) -> TimeInterval? {
        if isDeciding { return Self.deciding }
        if isBusy { return Self.watching }
        if let movedAt, now.timeIntervalSince(movedAt) < Self.linger { return Self.watching }
        guard let point, let screen = screen(), let visible = visible() else { return Self.watching }
        return point.y < screen.maxY - Self.nearTop && HoverRegion.contains(point, in: visible) ? nil : Self.watching
    }
}
