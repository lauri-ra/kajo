import Foundation

public struct Track: Hashable, Sendable {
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

    /// Nil for a radio station, which has no end.
    public let duration: TimeInterval?

    /// Nil in broadcasts, which do not say.
    public let position: TimeInterval?

    public init(track: Track, isPlaying: Bool, duration: TimeInterval? = nil, position: TimeInterval? = nil) {
        self.track = track
        self.isPlaying = isPlaying
        self.duration = duration
        self.position = position
    }

    /// Reads what Apple Music broadcasts whenever playback changes. Apple does
    /// not document it, so anything unexpected counts as stopped.
    public init?(broadcast: [AnyHashable: Any]?) {
        func text(_ key: String) -> String { broadcast?[key] as? String ?? "" }
        self.init(state: text("Player State"), title: text("Name"), artist: text("Artist"), album: text("Album"),
                  duration: (broadcast?["Total Time"] as? NSNumber)?.doubleValue)
    }

    /// Reads the answer from the script that asks Apple Music directly.
    public init?(scriptOutput: String) {
        let fields = scriptOutput.trimmingCharacters(in: .newlines)
            .split(separator: Self.separator, omittingEmptySubsequences: false).map(String.init)
        guard fields.count == 6 else { return nil }
        self.init(state: fields[0], title: fields[1], artist: fields[2], album: fields[3],
                  duration: Double(fields[4]), position: Double(fields[5]))
    }

    /// A control character, which no track name contains.
    private static let separator: Character = "\u{1F}"

    private init?(state: String, title: String, artist: String, album: String,
                  duration: Double?, position: Double? = nil) {
        switch state.lowercased() {
        case "playing", "fast forwarding", "rewinding": isPlaying = true
        case "paused": isPlaying = false
        default: return nil
        }
        track = Track(title: title, artist: artist, album: album)
        // Both sources count in milliseconds.
        self.duration = duration.flatMap { $0 > 0 ? $0 / 1000 : nil }
        self.position = position.map { max(0, $0 / 1000) }
    }
}

/// How far into the track playback is. Works out the time from when it was last
/// known, so nothing has to keep asking.
public struct Playhead: Equatable, Sendable {
    public let position: TimeInterval
    public let date: Date
    public let isMoving: Bool
    public let duration: TimeInterval?

    public init(position: TimeInterval = 0, date: Date = .distantPast, isMoving: Bool = false, duration: TimeInterval? = nil) {
        self.position = position
        self.date = date
        self.isMoving = isMoving
        self.duration = duration
    }

    public func elapsed(at now: Date) -> TimeInterval {
        let elapsed = position + (isMoving ? max(0, now.timeIntervalSince(date)) : 0)
        return min(elapsed, duration ?? .infinity)
    }
}

extension Track {
    /// Whether two sources mean the same song. Apple Music and macOS do not always agree
    /// on who made it or what the album is called.
    public func isSameSong(as other: Track) -> Bool {
        title == other.title && (artist == other.artist || (!album.isEmpty && album == other.album))
    }
}
