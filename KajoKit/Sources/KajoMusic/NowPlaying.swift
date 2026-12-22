import Foundation

public struct Track: Equatable, Sendable {
    public let title: String
    public let artist: String
    public let album: String

    public init(title: String, artist: String = "", album: String = "") {
        self.title = title
        self.artist = artist
        self.album = album
    }
}

/// What the player has loaded. A stopped player has nothing, so it is nil.
public struct NowPlaying: Equatable, Sendable {
    public let track: Track
    public let isPlaying: Bool

    public init(track: Track, isPlaying: Bool) {
        self.track = track
        self.isPlaying = isPlaying
    }

    /// Reads what Apple Music broadcasts whenever playback changes. Apple does
    /// not document it, so anything unexpected counts as stopped.
    public init?(broadcast: [AnyHashable: Any]?) {
        func text(_ key: String) -> String { broadcast?[key] as? String ?? "" }
        self.init(state: text("Player State"), title: text("Name"), artist: text("Artist"), album: text("Album"))
    }

    /// Reads the answer from the script that asks Apple Music directly.
    public init?(scriptOutput: String) {
        let fields = scriptOutput.trimmingCharacters(in: .newlines)
            .split(separator: Self.separator, omittingEmptySubsequences: false).map(String.init)
        guard fields.count == 4 else { return nil }
        self.init(state: fields[0], title: fields[1], artist: fields[2], album: fields[3])
    }

    /// A control character, which no track name contains.
    private static let separator: Character = "\u{1F}"

    private init?(state: String, title: String, artist: String, album: String) {
        switch state.lowercased() {
        case "playing", "fast forwarding", "rewinding": isPlaying = true
        case "paused": isPlaying = false
        default: return nil
        }
        track = Track(title: title, artist: artist, album: album)
    }
}
