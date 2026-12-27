import AppKit
import ImageIO
import KajoMusic

/// Follows whichever app is playing, other than Apple Music, through the reporter
/// in `KajoNowPlaying`. If a macOS update breaks that, only this goes quiet.
final class OtherPlayer: Player {
    private static let appleMusic = "com.apple.Music"

    private(set) var session = MusicSession()
    private(set) var artwork: CGImage?
    let isDenied = false
    var onChange: (() -> Void)?

    /// Called with covers macOS has for Apple Music, which gives scripts none for streamed songs.
    var onAppleMusicArtwork: ((Track, CGImage) -> Void)?

    /// Of the track the artwork came with.
    private var artworkAlbum: String?
    private var app: String?
    private var isStarted = false
    private var reporter: Reporter?
    private var pendingStop: Task<Void, Never>?

    func start() {
        guard !isStarted else { return }
        isStarted = true
        launch()
    }

    func stop() {
        guard isStarted else { return }
        isStarted = false
        reporter?.stop()
        reporter = nil
        clear()
    }

    func ask() {
        guard isStarted else { return }
        // It may have ended by itself. Trying again only when the island opens
        // cannot turn into an endless loop.
        if let reporter { reporter.send("report\n") } else { launch() }
    }

    func playPause() {
        guard let isPlaying = session.nowPlaying?.isPlaying else { return }
        session.expect(isPlaying: !isPlaying, now: .now)
        onChange?()
        send(isPlaying ? .pause : .play)
        Task {
            try? await Task.sleep(for: .seconds(MusicSession.settleDuration))
            ask()
        }
    }

    func skip(_ command: PlayerCommand) { send(command) }

    func seek(to position: TimeInterval) {
        session.jump(to: position, now: .now)
        onChange?()
        send(.seek(position))
    }

    func open() -> Bool { app.map(NSWorkspace.shared.bringForward) ?? false }

    private func send(_ command: PlayerCommand) { reporter?.send(command.reporterLine) }

    private func launch() {
        reporter = Reporter(onLine: { [weak self] in self?.receive($0) }, onEnd: { [weak self] in
            self?.reporter = nil
            self?.clear()
        })
    }

    private func receive(_ line: Data) {
        guard isStarted, let report = SystemPlayback.read(line) else { return }
        let track = report.playback?.nowPlaying?.track
        if let data = report.artwork {
            let image = CGImageSourceCreateWithData(data as CFData, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) }
            if image?.looksLike(artwork) != true { artwork = image }
            artworkAlbum = track?.album
        }
        pendingStop?.cancel()
        // Apple Music is followed by `MusicPlayer`.
        if report.playback?.app == Self.appleMusic {
            // Right after a track change the artwork can still be the old one.
            if let track, let artwork, track.album == artworkAlbum { onAppleMusicArtwork?(track, artwork) }
            clear()
            return
        }
        if let playback = report.playback, let next = playback.nowPlaying {
            app = playback.app
            session.receive(next, now: .now)
            onChange?()
            return
        }
        // Players can report nothing between two tracks. Wait a moment, or the
        // island would leave and come back.
        pendingStop = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.5))
            if !Task.isCancelled { self?.clear() }
        }
    }

    /// Keeps the artwork, which is sent again only when it changes.
    private func clear() {
        pendingStop?.cancel()
        guard app != nil else { return }
        app = nil
        session.receive(nil, now: .now)
        onChange?()
    }
}

/// The process that runs `KajoNowPlaying`. It ends by itself when Kajo does,
/// because its input closes.
private final class Reporter {
    private let process = Process()
    private let input = Pipe()
    private let output = Pipe()
    private var buffer = Data()
    private var onLine: ((Data) -> Void)?
    private var onEnd: (() -> Void)?

    /// Only loads the library and calls its one function.
    private static let script = """
        use DynaLoader;
        my $library = DynaLoader::dl_load_file($ARGV[0], 0) or exit 1;
        my $function = DynaLoader::dl_find_symbol($library, "kajo_report_now_playing") or exit 1;
        DynaLoader::dl_install_xsub("main::report", $function);
        report();
        """

    init?(onLine: @escaping (Data) -> Void, onEnd: @escaping () -> Void) {
        guard let library = Bundle.main.privateFrameworksURL?
            .appending(path: "KajoNowPlaying.framework/KajoNowPlaying") else { return nil }
        self.onLine = onLine
        self.onEnd = onEnd
        process.executableURL = URL(filePath: "/usr/bin/perl")
        process.arguments = ["-e", Self.script, library.path]
        // Perl can be told to load other code through its environment.
        process.environment = [:]
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        // Writing just after the process ended must not end Kajo as well.
        _ = fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        output.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            if data.isEmpty { handle.readabilityHandler = nil }
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.receive(data) } }
        }
        guard (try? process.run()) != nil else { return nil }
    }

    func send(_ line: String) { try? input.fileHandleForWriting.write(contentsOf: Data(line.utf8)) }

    func stop() {
        onLine = nil
        onEnd = nil
        try? input.fileHandleForWriting.close()
    }

    private func receive(_ data: Data) {
        guard !data.isEmpty else { onEnd?(); return }
        buffer.append(data)
        while let end = buffer.firstIndex(of: UInt8(ascii: "\n")) {
            onLine?(Data(buffer[..<end]))
            buffer = Data(buffer[buffer.index(after: end)...])
        }
    }
}
