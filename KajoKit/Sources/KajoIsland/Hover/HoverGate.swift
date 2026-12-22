import Foundation

/// Decides when the island is open, from a stream of "is the pointer over it?"
/// samples.
///
/// Hover is a hostile input. A pointer crossing the top of the screen on its way
/// to a menu would open the island several times a minute, and a pointer
/// travelling the few points between the pill and the card hanging below it would
/// close the island mid-reach. So opening waits for the pointer to stay, and
/// closing waits for it to stay away.
///
/// Pure and clock-free for the usual reason: all the interesting behaviour is in
/// the two cancellations, and checking those against a real mouse is not a test.
public struct HoverGate: Sendable, Equatable {

    /// How long the pointer must stay before the island opens.
    public static let dwell: TimeInterval = 0.25

    /// How long it must stay away before the island closes. Longer than the
    /// dwell on purpose: opening by accident is a distraction, closing by
    /// accident loses what someone was reading.
    public static let grace: TimeInterval = 0.35

    private enum Phase: Sendable, Equatable {
        case closed
        case opening(since: Date)
        case open
        case closing(since: Date)
    }

    private var phase: Phase = .closed

    public init() {}

    /// Whether the island should be open right now. Stays true through the
    /// closing grace period, which is what makes the travel between the island's
    /// two parts survivable.
    public var isOpen: Bool {
        switch phase {
        case .open, .closing: true
        case .closed, .opening: false
        }
    }

    /// Whether the caller must keep sampling on a timer.
    ///
    /// It must whenever anything is pending, because a pointer that stops dead
    /// on the island sends no further movement — without a timer the dwell would
    /// never finish. It must also keep sampling while open, since a pointer over
    /// Kajo's own window produces events that a global monitor cannot see, so
    /// leaving would go unnoticed.
    public var wantsSampling: Bool { phase != .closed }

    public mutating func open() { phase = .open }

    public mutating func reset() { phase = .closed }

    public mutating func update(pointerIsInside: Bool, now: Date, dwell: TimeInterval = Self.dwell) {
        switch (phase, pointerIsInside) {
        case (.closed, true):
            phase = .opening(since: now)

        case (.opening(let since), true):
            if now.timeIntervalSince(since) >= dwell { phase = .open }

        case (.opening, false):
            // Left before it earned the open. Nothing happened, and nothing on
            // screen moved.
            phase = .closed

        case (.open, false):
            phase = .closing(since: now)

        case (.closing, true):
            // Came back. Straight to open rather than through the dwell again:
            // this is one continuous hover, not a new one.
            phase = .open

        case (.closing(let since), false):
            if now.timeIntervalSince(since) >= Self.grace { phase = .closed }

        case (.closed, false), (.open, true):
            break
        }
    }
}
