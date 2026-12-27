import AppKit
import Observation
import SwiftUI

/// Introduces Kajo at its first launch, and again whenever asked from the menu.
///
/// The island waits for it the first time. Activities that are on from the start
/// may make macOS ask for a permission, which nobody can judge before knowing
/// what it is for.
@Observable
final class WelcomeWindow: NSObject, NSWindowDelegate {
    /// True until the window has been closed once.
    private(set) var isPending: Bool

    @ObservationIgnored private var onFinish: (() -> Void)?
    @ObservationIgnored private var window: NSWindow?
    @ObservationIgnored private let defaults: UserDefaults
    private static let key = "hasSeenWelcome"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        isPending = !defaults.bool(forKey: Self.key)
    }

    /// Runs `action` at once, or after the introduction if that is still to come.
    func finishFirst(then action: @escaping () -> Void, content: () -> some View) {
        guard isPending else { return action() }
        onFinish = action
        show(content: content)
    }

    func show(content: () -> some View) {
        if window == nil {
            let view = NSHostingView(rootView: content())
            // The picture reaches under the hidden title bar, so leave no room for it.
            view.safeAreaRegions = []
            let window = NSWindow(contentRect: CGRect(origin: .zero, size: view.fittingSize),
                                  styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
            window.contentView = view
            window.title = "Welcome to Kajo"
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.isMovableByWindowBackground = true
            window.backgroundColor = .black
            window.appearance = NSAppearance(named: .darkAqua)
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.center()
            self.window = window
        }
        // Kajo has no Dock icon, so a window left behind others would be hard to find.
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
        window?.orderFrontRegardless()
    }

    func close() { window?.close() }

    /// Closing the window counts as being done with it. Quitting does not, so it
    /// comes back at the next launch.
    func windowWillClose(_ notification: Notification) {
        window = nil
        guard isPending else { return }
        isPending = false
        defaults.set(true, forKey: Self.key)
        onFinish?()
        onFinish = nil
    }
}
