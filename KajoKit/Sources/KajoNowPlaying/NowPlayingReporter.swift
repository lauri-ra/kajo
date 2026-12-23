import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Reports what any app is playing, one line of JSON per change, and passes on
/// playback commands read from its input.
///
/// macOS tells only its own programs what is playing. So this is a library that
/// Kajo has Apple's `perl` load, and it runs inside that process, never in Kajo.
/// It depends on no other module, because `perl` would have to find those too.
/// `SystemPlayback` and `PlayerCommand` in `KajoMusic` are the other end.
@_cdecl("kajo_report_now_playing")
public func reportNowPlaying() {
    // The script calls this on the main thread.
    MainActor.assumeIsolated {
        guard let reporter = NowPlayingReporter(
            framework: "/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote") else { return }
        reporter.start()
        withExtendedLifetime(reporter) { RunLoop.main.run() }
    }
}

@MainActor
private final class NowPlayingReporter: NSObject {
    private typealias Register = @convention(c) (DispatchQueue) -> Void
    private typealias GetClient = @convention(c) (DispatchQueue, @escaping @convention(block) (NSObject?) -> Void) -> Void
    private typealias GetInfo = @convention(c) (DispatchQueue, @escaping @convention(block) (NSDictionary?) -> Void) -> Void
    private typealias GetIsPlaying = @convention(c) (DispatchQueue, @escaping @convention(block) (Bool) -> Void) -> Void
    private typealias SendCommand = @convention(c) (UInt32, CFDictionary?) -> Bool
    private typealias SetElapsedTime = @convention(c) (Double) -> Void

    private let register: Register
    private let getClient: GetClient
    private let getInfo: GetInfo
    private let getIsPlaying: GetIsPlaying
    private let sendCommand: SendCommand
    private let setElapsedTime: SetElapsedTime

    private var pendingReport: DispatchWorkItem?
    private var lastArtwork: Data?
    private var input = Data()

    /// Nil if this version of macOS lacks something that is needed.
    init?(framework: String) {
        guard let library = dlopen(framework, RTLD_NOW) else { return nil }
        func function<Function>(_ name: String, as type: Function.Type) -> Function? {
            dlsym(library, "MRMediaRemote" + name).map { unsafeBitCast($0, to: type) }
        }
        guard let register = function("RegisterForNowPlayingNotifications", as: Register.self),
              let getClient = function("GetNowPlayingClient", as: GetClient.self),
              let getInfo = function("GetNowPlayingInfo", as: GetInfo.self),
              let getIsPlaying = function("GetNowPlayingApplicationIsPlaying", as: GetIsPlaying.self),
              let sendCommand = function("SendCommand", as: SendCommand.self),
              let setElapsedTime = function("SetElapsedTime", as: SetElapsedTime.self) else { return nil }
        self.register = register
        self.getClient = getClient
        self.getInfo = getInfo
        self.getIsPlaying = getIsPlaying
        self.sendCommand = sendCommand
        self.setElapsedTime = setElapsedTime
        super.init()
    }

    func start() {
        for name in ["InfoDidChange", "ApplicationDidChange", "ApplicationIsPlayingDidChange"] {
            NotificationCenter.default.addObserver(
                self, selector: #selector(changed), name: Notification.Name("kMRMediaRemoteNowPlaying\(name)Notification"),
                object: nil)
        }
        FileHandle.standardInput.readabilityHandler = { handle in
            let data = handle.availableData
            // Kajo has quit, or no longer wants reports.
            if data.isEmpty { exit(0) }
            DispatchQueue.main.async { MainActor.assumeIsolated { self.receive(data) } }
        }
        register(.main)
        report()
    }

    /// One change arrives as a burst of notices, some sent while the app is
    /// already the new one but the track still the old.
    @objc private func changed() {
        pendingReport?.cancel()
        let next = DispatchWorkItem { MainActor.assumeIsolated { self.report() } }
        pendingReport = next
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1, execute: next)
    }

    private func report() {
        getClient(.main) { client in
            // A browser plays through a process of its own, whose parent is the app.
            let app = ["parentApplicationBundleIdentifier", "bundleIdentifier"].lazy
                .compactMap { client?.value(forKey: $0) as? String }.first { !$0.isEmpty }
            self.getIsPlaying(.main) { isPlaying in
                self.getInfo(.main) { info in
                    MainActor.assumeIsolated { self.write(app: app, isPlaying: isPlaying, info: info) }
                }
            }
        }
    }

    private func write(app: String?, isPlaying: Bool, info: NSDictionary?) {
        func value<Value>(_ key: String) -> Value? { info?["kMRMediaRemoteNowPlayingInfo" + key] as? Value }
        var line: [String: Any] = ["isPlaying": isPlaying]
        line["app"] = app
        line["title"] = value("Title") as String?
        line["artist"] = value("Artist") as String?
        line["album"] = value("Album") as String?
        // Live streams can claim to last forever, which JSON cannot express.
        if let duration: Double = value("Duration"), duration.isFinite, duration > 0 { line["duration"] = duration }
        if let elapsed: Double = value("ElapsedTime"), elapsed.isFinite {
            let since = (value("Timestamp") as Date?).map { max(0, Date.now.timeIntervalSince($0)) } ?? 0
            line["position"] = isPlaying ? elapsed + since * (value("PlaybackRate") ?? 1) : elapsed
        }
        // Sent only when it changes, and empty when there is none any more.
        let artwork: Data? = value("ArtworkData")
        if artwork != lastArtwork {
            lastArtwork = artwork
            line["artwork"] = artwork.flatMap(thumbnail)?.base64EncodedString() ?? ""
        }
        guard var data = try? JSONSerialization.data(withJSONObject: line) else { return }
        data.append(UInt8(ascii: "\n"))
        try? FileHandle.standardOutput.write(contentsOf: data)
    }

    private func receive(_ data: Data) {
        input.append(data)
        while let end = input.firstIndex(of: UInt8(ascii: "\n")) {
            perform(String(decoding: input[..<end], as: UTF8.self))
            input = Data(input[input.index(after: end)...])
        }
    }

    private func perform(_ command: String) {
        let words = command.split(separator: " ")
        switch words.first {
        case "report": report()
        case "play": _ = sendCommand(0, nil)
        case "pause": _ = sendCommand(1, nil)
        case "next": _ = sendCommand(4, nil)
        case "previous": _ = sendCommand(5, nil)
        case "seek": if let position = words.last.flatMap({ Double($0) }) { setElapsedTime(position) }
        default: break
        }
    }

    /// Artwork can be thousands of pixels wide, and the island shows it small.
    private func thumbnail(_ image: Data) -> Data? {
        let result = NSMutableData()
        guard let source = CGImageSourceCreateWithData(image as CFData, nil),
              let small = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceCreateThumbnailWithTransform: true,
                  kCGImageSourceThumbnailMaxPixelSize: 160,
              ] as CFDictionary),
              let destination = CGImageDestinationCreateWithData(result, UTType.png.identifier as CFString, 1, nil)
        else { return nil }
        CGImageDestinationAddImage(destination, small, nil)
        return CGImageDestinationFinalize(destination) ? result as Data : nil
    }
}
