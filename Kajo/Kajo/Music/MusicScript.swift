import CoreGraphics
import Foundation
import ImageIO
import KajoMusic

/// Asks Apple Music what is playing and for the artwork, which broadcasts leave
/// out, and passes on the playback buttons. Each script runs in its own process, because an answer can take
/// seconds, and much longer while macOS is asking the user for permission.
nonisolated enum MusicScript {
    enum Answer: Sendable {
        case answered(NowPlaying?, artwork: CGImage?)
        case denied
        case failed
    }

    enum Command: Sendable {
        // Not a toggle: pressing twice must not undo what the icon shows.
        case play, pause

        /// Like the keyboard's key: back to the start of the track, or to the
        /// previous one when already there.
        case previous, next
        case seek(TimeInterval)

        fileprivate var source: String {
            switch self {
            case .play: "play"
            case .pause: "pause"
            case .previous: "back track"
            case .next: "next track"
            // Always a decimal point, whatever the user's region.
            case .seek(let position): "set player position to \(String(format: "%.2f", position))"
            }
        }
    }

    /// One at a time, so quick clicks take effect in the order they were made.
    private static let commands = DispatchQueue(label: "com.lauri-ra.Kajo.music-commands", qos: .userInitiated)

    /// Checking first matters: talking to a closed app would open it.
    private static let source = """
        on run {artworkPath}
          if application id "com.apple.Music" is not running then return ""
          set sep to character id 31
          with timeout of 120 seconds
            tell application id "com.apple.Music"
              set s to player state as text
              if s is "stopped" then return s
              set t to current track
              set answer to s & sep & (name of t) & sep & (artist of t) & sep & (album of t)
              set trackLength to 0
              try
                set trackLength to round ((duration of t) * 1000)
              end try
              try
                set artworkData to raw data of artwork 1 of t
                set f to open for access (POSIX file artworkPath) with write permission
                write artworkData to f
                close access f
              end try
              -- Last, because fetching artwork can take seconds. Whole numbers,
              -- because the decimal separator follows the user's region.
              set trackPosition to 0
              try
                set trackPosition to round ((player position) * 1000)
              end try
              return answer & sep & trackLength & sep & trackPosition
            end tell
          end timeout
        end run
        """

    static func ask() async -> Answer {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async { continuation.resume(returning: fetch()) }
        }
    }

    /// Returns whether the user has denied permission. Other failures, such as a
    /// radio station with no next track, need no reaction.
    static func send(_ command: Command) async -> Bool {
        let source = """
            if application id "com.apple.Music" is running then
              with timeout of 120 seconds
                tell application id "com.apple.Music" to \(command.source)
              end timeout
            end if
            """
        return await withCheckedContinuation { continuation in
            commands.async { continuation.resume(returning: execute(["-e", source])?.isDenied ?? false) }
        }
    }

    private static func fetch() -> Answer {
        let file = FileManager.default.temporaryDirectory.appending(path: "kajo-artwork-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: file) }
        guard let result = execute(["-e", source, file.path]) else { return .failed }
        if result.isDenied { return .denied }
        guard result.succeeded else { return .failed }
        return .answered(NowPlaying(scriptOutput: result.output), artwork: thumbnail(of: file))
    }

    /// Waits for the script to finish, so never call this on the main thread.
    private static func execute(_ arguments: [String]) -> (output: String, succeeded: Bool, isDenied: Bool)? {
        let process = Process(), output = Pipe(), errors = Pipe()
        process.executableURL = URL(filePath: "/usr/bin/osascript")
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = output
        process.standardError = errors
        guard (try? process.run()) != nil else { return nil }
        let text = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        let message = String(decoding: errors.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        let succeeded = process.terminationStatus == 0
        // errAEEventNotPermitted: the user said no, now or earlier.
        return (text, succeeded, !succeeded && message.contains("-1743"))
    }

    /// Artwork can be thousands of pixels wide, and the island shows it small.
    private static func thumbnail(of file: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: 160,
        ] as CFDictionary)
    }
}
