import AppKit
import KajoKit
import SwiftUI

/// Owns the island's window and keeps its geometry true.
///
/// The panel is built once and re-framed afterwards, because tearing a window
/// down and putting a new one up loses its place in the window order. Every
/// number it is framed from changes when the display configuration does, so the
/// screen-parameters notification is not an optional refinement.
final class IslandController {

    private var panel: NotchPanel?
    private let container = PassthroughContainerView()
    private let pill = NSHostingView(rootView: CollapsedPill())

    /// How far the resting island hangs below the housing. The only part of it
    /// anyone can see, since the housing itself has no pixels.
    private static let restingHeight: CGFloat = 14

    func start() {
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(displayConfigurationChanged),
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil
        )

        container.addSubview(pill)
        layOut()
    }

    @objc private func displayConfigurationChanged() {
        layOut()
    }

    /// Places the panel, or hides it when there is nowhere to put it.
    private func layOut() {
        // No screens at all is what a shut lid looks like, and there is nowhere
        // to put a window then.
        guard let metrics = ScreenMetrics.forIsland() else {
            panel?.orderOut(nil)
            return
        }

        let panel = existingPanel(framedTo: metrics.frame)

        // The panel's own coordinates start at the screen's corner, which is not
        // the global origin on any display but the main one — and can be negative.
        let pillRect = metrics
            .restingIslandFrame(height: Self.restingHeight)
            .offsetBy(dx: -metrics.frame.minX, dy: -metrics.frame.minY)

        container.frame = NSRect(origin: .zero, size: metrics.frame.size)
        container.interactiveRects = [pillRect]
        pill.frame = pillRect

        panel.orderFrontRegardless()
    }

    private func existingPanel(framedTo frame: NSRect) -> NotchPanel {
        if let panel {
            panel.setFrame(frame, display: true)
            return panel
        }

        let panel = NotchPanel(contentRect: frame)
        panel.contentView = container
        self.panel = panel
        return panel
    }
}
