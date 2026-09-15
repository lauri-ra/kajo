import AppKit
import KajoKit
import Observation
import SwiftUI

/// Owns the island's window and keeps its geometry true.
///
/// The panel is built once and re-framed afterwards, because replacing a window
/// loses its place in the window order. Geometry stays here rather than in
/// SwiftUI: the frame decides where clicks land, so a size SwiftUI reported back
/// would always be one layout pass behind.
final class IslandController {

    private let store: AttentionStore

    private var panel: NotchPanel?
    private let container = PassthroughContainerView()
    private let island: NSHostingView<IslandView>

    private var hover: HoverMonitor?

    /// Whether the pointer has earned the expanded presentation. A fact about
    /// the pointer, not about any agent, so nothing outside this class sees it.
    private var isExpanded = false

    private static let restingDrop: CGFloat = 14

    /// The island when it has something to say. Two fixed sizes: a width that
    /// tracked the text would re-frame the window whenever a project name
    /// changed.
    private static let speakingDrop: CGFloat = 24
    private static let speakingWidth: CGFloat = 280

    /// How far outside the island still counts as hovering. Hover takes nothing
    /// away from anyone, unlike the click regions, so a generous target is free.
    private static let hoverSlop: CGFloat = 4

    init(store: AttentionStore) {
        self.store = store

        // Placeholders; the first layOut replaces them before anything renders.
        island = NSHostingView(
            rootView: IslandView(
                state: store.collapsed,
                buckets: store.buckets,
                isExpanded: false,
                bodyWidth: ScreenMetrics.housinglessIslandWidth,
                drop: Self.restingDrop,
                topInset: 0
            )
        )

        // Built here so it exists before the first layOut, which is what tells it
        // where the island is. One made later is told nothing and goes on testing
        // the pointer against an empty rect.
        hover = HoverMonitor { [weak self] isOpen in
            self?.setExpanded(isOpen)
        }
    }

    func start() {
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(displayConfigurationChanged),
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil
        )

        container.addSubview(island)
        observeStore()
        layOut()

        // After the first layOut, so the opening sample has a real region and a
        // pointer already sitting on the notch counts as a hover.
        hover?.start()
    }

    private func setExpanded(_ expanded: Bool) {
        guard expanded != isExpanded else { return }

        isExpanded = expanded
        layOut()
    }

    @objc private func displayConfigurationChanged() {
        layOut()
    }

    /// Watches the properties the island draws from.
    ///
    /// `withObservationTracking` fires once, so re-registering from the handler
    /// is what makes it ongoing. The hop to a new main-actor turn is needed too:
    /// the handler runs before the new value is stored.
    private func observeStore() {
        withObservationTracking {
            _ = store.collapsed

            // Read even while collapsed: a new row changes the card's height, so
            // it has to re-frame the window and not only redraw it.
            _ = store.buckets
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                self.observeStore()
                self.layOut()
            }
        }
    }

    /// Places the panel, or hides it when there is nowhere to put it.
    private func layOut() {
        // No screens at all is what a shut lid looks like.
        guard let metrics = ScreenMetrics.forIsland() else {
            panel?.orderOut(nil)
            return
        }

        let panel = existingPanel(framedTo: metrics.frame)
        let target = target(in: metrics)

        let islandRect = metrics.islandFrame(
            width: target.width + 2 * IslandChrome.shoulder,
            drop: target.drop
        )

        container.frame = NSRect(origin: .zero, size: metrics.frame.size)

        // Assigned directly and never animated, because a hosting view whose own
        // frame animates scales its content instead of laying it out again.
        island.frame = inPanel(stageFrame(in: metrics), on: metrics)
        island.rootView = IslandView(
            state: store.collapsed,
            buckets: store.buckets,
            isExpanded: isExpanded,
            bodyWidth: target.width,
            drop: target.drop,
            topInset: metrics.notchFrame?.height ?? 0
        )

        // These jump to the final rect while the island is still travelling. A
        // pointer moving onto a card that is still growing would otherwise land
        // outside the region and start the grace timer closing it.
        container.interactiveRects = [inPanel(islandRect, on: metrics)]
        hover?.updateRegion(islandRect.insetBy(dx: -Self.hoverSlop, dy: -Self.hoverSlop))

        panel.orderFrontRegardless()
    }

    /// A screen-space rect in the panel's own coordinates, which start at the
    /// screen's corner and can be negative on a second display.
    private func inPanel(_ rect: CGRect, on metrics: ScreenMetrics) -> CGRect {
        rect.offsetBy(dx: -metrics.frame.minX, dy: -metrics.frame.minY)
    }

    private var isResting: Bool {
        if case .idle = store.collapsed { return true }
        return false
    }

    /// How big the island is trying to be. Every size grows from the same
    /// centre, so it never appears to slide sideways.
    private func target(in metrics: ScreenMetrics) -> (width: CGFloat, drop: CGFloat) {
        let restingWidth = metrics.restingIslandFrame(drop: 0).width

        if isExpanded {
            return (
                max(restingWidth, ExpandedIslandMetrics.width),
                ExpandedIslandMetrics.drop(for: store.buckets)
            )
        }

        if isResting { return (restingWidth, Self.restingDrop) }

        return (max(restingWidth, Self.speakingWidth), Self.speakingDrop)
    }

    /// The area the island is drawn inside. Sized for the expanded card even
    /// while collapsed, so it changes only when the row count does — never while
    /// the island is moving, which is the one time a resize would show.
    private func stageFrame(in metrics: ScreenMetrics) -> CGRect {
        let widest = max(ExpandedIslandMetrics.width, Self.speakingWidth)
        let deepest = max(
            ExpandedIslandMetrics.drop(for: store.buckets),
            Self.speakingDrop,
            Self.restingDrop
        )

        return metrics.islandFrame(
            width: widest + 2 * (IslandChrome.shoulder + IslandChrome.shadowMargin),
            drop: deepest + IslandChrome.shadowMargin
        )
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
