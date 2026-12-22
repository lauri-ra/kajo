import Foundation

/// How long the island's movements take. Drawing and timing share these, so a
/// readable hold starts only once the content has finished arriving.
public struct IslandMotion: Equatable, Sendable {
    public let entrance: TimeInterval
    public let retreat: TimeInterval

    /// Moments inside a movement when the drawing changes pose, measured from
    /// its start. Each needs a wake-up of its own.
    public let widenDelay: TimeInterval
    public let contentRevealDelay: TimeInterval
    public let retreatTravelDelay: TimeInterval

    private static let scale = 1.25

    public static let standard = Self(
        entrance: 0.36 * scale, retreat: 0.32 * scale,
        widenDelay: 0.12 * scale, contentRevealDelay: 0.18 * scale, retreatTravelDelay: 0.14 * scale
    )

    /// A short fade in place, with no poses in between.
    public static let reduced = Self(
        entrance: 0.16, retreat: standard.retreat,
        widenDelay: 0, contentRevealDelay: 0, retreatTravelDelay: 0
    )
}
