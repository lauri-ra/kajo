import CoreGraphics
import Foundation
import ImageIO
import KajoMusic

/// Asks Apple Music what is playing and for the artwork, which broadcasts leave
/// out. Each question runs in its own process, because an answer can take
/// seconds, and much longer while macOS is asking the user for permission.
nonisolated enum MusicScript {
    enum Answer: Sendable {
        case answered(NowPlaying?, artwork: CGImage?)
        case denied
        case failed
    }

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
              try
                set artworkData to raw data of artwork 1 of t
                set f to open for access (POSIX file artworkPath) with write permission
                write artworkData to f
                close access f
              end try
              return answer
            end tell
          end timeout
        end run
        """

    static func ask() async -> Answer {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async { continuation.resume(returning: run()) }
        }
    }

    private static func run() -> Answer {
        let file = FileManager.default.temporaryDirectory.appending(path: "kajo-artwork-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: file) }
        let process = Process(), output = Pipe(), errors = Pipe()
        process.executableURL = URL(filePath: "/usr/bin/osascript")
        process.arguments = ["-e", source, file.path]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = output
        process.standardError = errors
        guard (try? process.run()) != nil else { return .failed }
        let text = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        let message = String(decoding: errors.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            // errAEEventNotPermitted: the user said no, now or earlier.
            return message.contains("-1743") ? .denied : .failed
        }
        return .answered(NowPlaying(scriptOutput: text), artwork: thumbnail(of: file))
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
