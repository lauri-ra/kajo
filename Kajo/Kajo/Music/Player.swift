import AppKit
import KajoMusic

/// One way of following and controlling playback.
protocol Player: AnyObject {
    var session: MusicSession { get }
    var artwork: CGImage? { get }

    /// The user has not allowed Kajo to control it.
    var isDenied: Bool { get }
    var onChange: (() -> Void)? { get set }

    func start()
    func stop()

    /// Asks for the current state, for what is never announced.
    func ask()
    func playPause()
    func skip(_ command: PlayerCommand)
    func seek(to position: TimeInterval)

    /// Returns whether the player could be brought forward.
    func open() -> Bool
}

extension NSWorkspace {
    /// Opening a running app also brings back a window that was closed. Never
    /// starts one that is not running.
    func bringForward(_ bundleID: String) -> Bool {
        guard !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty,
              let app = urlForApplication(withBundleIdentifier: bundleID) else { return false }
        openApplication(at: app, configuration: OpenConfiguration())
        return true
    }
}

extension CGImage {
    /// The same cover is often read again after a skip. Showing the copy would fade
    /// between two equal pictures.
    func looksLike(_ other: CGImage?) -> Bool {
        guard let other, width == other.width, height == other.height else { return false }
        return self === other || dataProvider?.data == other.dataProvider?.data
    }
}
