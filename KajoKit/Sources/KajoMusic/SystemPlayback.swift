import Foundation

/// What macOS considers to be playing, in whichever app. The media keys control
/// the same one.
public struct SystemPlayback: Equatable, Sendable {
    /// The app's bundle identifier.
    public let app: String

    /// Nil while the app has no track.
    public let nowPlaying: NowPlaying?

    /// Reads one line from `KajoNowPlaying`. The artwork is nil when it has not
    /// changed, and empty when there is none any more.
    public static func read(_ line: Data) -> (playback: SystemPlayback?, artwork: Data?)? {
        guard let report = try? JSONDecoder().decode(Report.self, from: line) else { return nil }
        guard let app = report.app else { return (nil, report.artwork) }
        let nowPlaying = report.title.flatMap { title in
            title.isEmpty ? nil : NowPlaying(
                track: Track(title: title, artist: report.artist ?? "", album: report.album ?? ""),
                isPlaying: report.isPlaying, duration: report.duration, position: report.position.map { max(0, $0) })
        }
        return (SystemPlayback(app: app, nowPlaying: nowPlaying), report.artwork)
    }

    private struct Report: Decodable {
        let app: String?
        let isPlaying: Bool
        let title: String?
        let artist: String?
        let album: String?
        let duration: Double?
        let position: Double?
        let artwork: Data?
    }
}

/// Which of the two connections the island follows.
public enum PlayerSource: Equatable, Sendable {
    /// Apple Music has its own connection, which does not depend on a workaround.
    case appleMusic
    case otherApp

    /// `other` is nil whenever macOS says that Apple Music is the current player.
    public static func choose(appleMusic: NowPlaying?, other: NowPlaying?) -> PlayerSource {
        guard let other else { return .appleMusic }
        // A paused video must not hide music that is playing.
        return !other.isPlaying && appleMusic?.isPlaying == true ? .appleMusic : .otherApp
    }
}
