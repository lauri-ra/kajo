import Foundation

/// Deliberate recovery on a display without a notch: dwell at the edge to
/// reveal a lip, then dwell on that lip to expand the island. The two clocks
/// never share credit, including when the pointer leaves and comes back.
public struct EdgeHoverGate: Equatable, Sendable {
    public enum Stage: Equatable, Sendable { case hidden, lip, expanded }

    public static let lipDwell: TimeInterval = 0.25

    /// Shorter than the first dwell: by the time the lip is showing, the pointer
    /// has already proved it means to be here, and the rest of the app moves in
    /// about this long. A longer wait reads as the island being stuck.
    public static let expandDwell: TimeInterval = 0.15

    private var reveal = HoverGate()
    private var expand = HoverGate()

    public init() {}

    public var stage: Stage {
        if expand.isOpen { return .expanded }
        return reveal.isOpen ? .lip : .hidden
    }

    public var wantsSampling: Bool { reveal.wantsSampling || expand.wantsSampling }

    public mutating func openExpanded() {
        reveal.open()
        expand.open()
    }

    public mutating func reset() { self = Self() }

    public mutating func update(
        pointerInSensor: Bool,
        pointerOnLip: Bool,
        pointerInExpandedRegion: Bool,
        now: Date
    ) {
        if stage == .expanded {
            expand.update(pointerIsInside: pointerInSensor || pointerOnLip || pointerInExpandedRegion, now: now)
            if !expand.isOpen { reset() }
            return
        }

        // The future lip is not a recovery target until the edge dwell earns it.
        let onLip = reveal.isOpen && pointerOnLip
        reveal.update(pointerIsInside: pointerInSensor || onLip, now: now, dwell: Self.lipDwell)
        guard reveal.isOpen else { expand.reset(); return }

        // A stationary pointer at the top edge is now on the revealed lip, too.
        // Travelling through a corridor alone must never earn the second dwell.
        expand.update(pointerIsInside: pointerInSensor || pointerOnLip, now: now, dwell: Self.expandDwell)
    }
}
