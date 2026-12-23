import Foundation

public enum PlayerCommand: Equatable, Sendable {
    // Not a toggle: pressing twice must not undo what the icon shows.
    case play, pause

    /// Like the keyboard's key: back to the start of the track, or to the
    /// previous one when already there.
    case previous, next
    case seek(TimeInterval)

    /// The line `KajoNowPlaying` understands. Always a decimal point, whatever
    /// the user's region.
    public var reporterLine: String {
        switch self {
        case .play: "play\n"
        case .pause: "pause\n"
        case .previous: "previous\n"
        case .next: "next\n"
        case .seek(let position): "seek \(String(format: "%.2f", position))\n"
        }
    }
}
