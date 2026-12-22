import AppKit
import KajoMusic

/// Follows Apple Music without polling: its broadcasts say when something
/// changed, and a question fills in the artwork.
final class MusicPlayer: NSObject {
    private static let bundleID = "com.apple.Music"

    private(set) var session = MusicSession()
    private(set) var artwork: CGImage?

    /// The user has not allowed Kajo to ask Apple Music questions. Titles still
    /// work, since broadcasts need no permission.
    private(set) var isDenied = false
    var onChange: (() -> Void)?

    private var isStarted = false
    private var isAsking = false
    private var shouldAskAgain = false
    private var pendingStop: Task<Void, Never>?

    func start() {
        guard !isStarted else { return }
        isStarted = true
        // Kajo is never the active app, and by default macOS holds broadcasts
        // back from inactive apps.
        DistributedNotificationCenter.default().addObserver(
            self, selector: #selector(playbackChanged), name: Notification.Name("com.apple.Music.playerInfo"),
            object: nil, suspensionBehavior: .deliverImmediately)
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(appQuit), name: NSWorkspace.didTerminateApplicationNotification, object: nil)
        ask()
    }

    func stop() {
        guard isStarted else { return }
        isStarted = false
        DistributedNotificationCenter.default().removeObserver(self)
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        receive(nil)
    }

    func ask() {
        guard isStarted else { return }
        guard !isAsking else { shouldAskAgain = true; return }
        guard !NSRunningApplication.runningApplications(withBundleIdentifier: Self.bundleID).isEmpty else { return }
        isAsking = true
        shouldAskAgain = false
        Task {
            var answer = await askOnce()
            // A streamed track can start before its artwork has arrived.
            if case .answered(.some, artwork: nil) = answer, !shouldAskAgain {
                try? await Task.sleep(for: .seconds(2))
                answer = await askOnce()
            }
            isAsking = false
            if shouldAskAgain { ask() }
        }
    }

    private func askOnce() async -> MusicScript.Answer {
        let changes = session.changes
        let answer = await MusicScript.ask()
        guard isStarted else { return .failed }
        switch answer {
        case .answered(let nowPlaying, let image):
            isDenied = false
            if session.receiveAnswer(nowPlaying, askedAt: changes, now: .now), let image { artwork = image }
        case .denied:
            isDenied = true
        case .failed:
            break
        }
        onChange?()
        return answer
    }

    private func receive(_ next: NowPlaying?) {
        pendingStop?.cancel()
        let album = session.nowPlaying?.track.album
        if session.receive(next, now: .now) {
            // Tracks from one album nearly always share artwork, so keeping it
            // avoids a flash of the placeholder.
            if next == nil || next?.track.album != album || album?.isEmpty == true { artwork = nil }
            if next != nil { ask() }
        }
        onChange?()
    }

    @objc private func playbackChanged(_ notification: Notification) {
        if let next = NowPlaying(broadcast: notification.userInfo) { receive(next); return }
        // Music can also report a stop between two tracks. Wait a moment, or the
        // island would leave and come back at every track change.
        pendingStop?.cancel()
        pendingStop = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.5))
            if !Task.isCancelled { self?.receive(nil) }
        }
    }

    @objc private func appQuit(_ notification: Notification) {
        let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
        if app?.bundleIdentifier == Self.bundleID { receive(nil) }
    }
}
