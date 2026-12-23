import AppKit
import SwiftUI

/// The window the island lives in.
///
/// It covers the whole screen and draws almost nothing, so expanding the island
/// later moves pixels rather than resizing a window. That only works because the
/// content view refuses clicks everywhere the island is not actually visible —
/// without that, this panel would swallow every click on the display.
final class NotchPanel: NSPanel {

    init(contentRect: NSRect) {
        super.init(
            contentRect: contentRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        // Order matters here. Setting isFloatingPanel rewrites the window level
        // to 3, so assigning it after the level would silently drop the island
        // behind the menu bar with nothing to notice.
        isFloatingPanel = true
        level = .statusBar

        isOpaque = false
        backgroundColor = .clear
        hasShadow = false

        // A panel hides itself when its app stops being active, and Kajo is never
        // the active app — left alone this makes the island disappear for good.
        hidesOnDeactivate = false

        // Transient hides it during Mission Control, where it would cover the
        // names of the desktops.
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
    }

    /// Never, permanently. A panel that takes keyboard focus takes it away from
    /// the terminal and does not hand it back, and nothing on screen says that
    /// happened — the user is just left typing into nothing.
    override var canBecomeKey: Bool { false }

    override var canBecomeMain: Bool { false }
}

/// The panel's content view, which decides what a click means.
///
/// Anything this returns nil for reaches whatever is underneath: a menu bar
/// item, another app's window, the desktop. Since the panel covers the entire
/// screen, that is the normal answer and accepting a click is the exception.
final class PassthroughContainerView: NSView {

    /// The parts of the island that are actually drawn, in this view's own
    /// coordinates. Everything outside them belongs to whatever is below.
    var interactiveRects: [NSRect] = []

    override func hitTest(_ point: NSPoint) -> NSView? {
        // The point arrives measured from the parent's corner, and the rects are
        // measured from this view's own. They happen to be the same corner today,
        // so skipping this would work by luck until the view is ever nested.
        let local: NSPoint = convert(point, from: superview)

        // Saying no is the normal answer: the panel covers the whole screen, and
        // almost all of it belongs to whatever is underneath. An empty list means
        // the island is mid-move and owns nothing, which fails the right way.
        guard interactiveRects.contains(where: { $0.contains(local) }) else { return nil }

        // Hand back the deepest subview under the point rather than this view,
        // which has no behaviour of its own — returning it would take the click
        // away from the island and then do nothing with it.
        return super.hitTest(point)
    }
}

/// macOS spends the first click on an inactive window on activating it. This
/// panel never becomes active, so every click has to count.
final class IslandHostingView: NSHostingView<IslandView> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
