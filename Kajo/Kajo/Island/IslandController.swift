import AppKit
import KajoKit
import Observation
import SwiftUI

/// Owns the island's window, keeps its geometry true, and re-draws it when the
/// store says something changed.
///
/// The panel is built once and re-framed afterwards, because tearing a window
/// down and putting a new one up loses its place in the window order. Every
/// number it is framed from changes when the display configuration does, so the
/// screen-parameters notification is not an optional refinement.
///
/// Geometry stays here rather than in SwiftUI on purpose. The frame decides
/// where clicks are accepted, so if SwiftUI sized itself and reported back, the
/// hit-testing region would always be one layout pass behind what is on screen.
final class IslandController {

    private let store: AttentionStore

    private var panel: NotchPanel?
    private let container = PassthroughContainerView()
    private let island: NSHostingView<IslandView>

    private var hover: HoverMonitor?

    /// Whether the pointer has earned the expanded presentation. Owned here
    /// rather than in the store: it is a fact about the pointer, not about any
    /// agent, and nothing outside this class has any business knowing it.
    private var isExpanded = false

    /// How far the resting island reaches below the housing. The only part of it
    /// anyone can see: the rest of its frame covers the cutout, which has no
    /// pixels behind it.
    private static let restingDrop: CGFloat = 14

    /// The island when it has something to say. Two sizes and no more: a width
    /// that tracked the text would mean measuring strings built from project
    /// names and re-framing the window whenever one changed, which is both
    /// jittery and the feedback loop this class exists to avoid.
    private static let speakingDrop: CGFloat = 24
    private static let speakingWidth: CGFloat = 280

    /// How far outside the drawn island still counts as hovering. Hover takes
    /// nothing away from anyone — unlike the click regions — so a target a few
    /// points larger than the pixels costs nothing and forgives a shaky hand.
    private static let hoverSlop: CGFloat = 4

    init(store: AttentionStore) {
        self.store = store
        island = NSHostingView(
            rootView: IslandView(
                state: store.collapsed,
                buckets: store.buckets,
                isExpanded: false,
                visibleDrop: Self.restingDrop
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
    /// `withObservationTracking` fires once and then forgets, so re-registering
    /// from inside the change handler is what turns it into an ongoing
    /// subscription. The hop to a new main-actor turn is also required: the
    /// handler runs *before* the new value is stored, so reading it here would
    /// hand back the old one.
    private func observeStore() {
        withObservationTracking {
            _ = store.collapsed

            // Read even while collapsed: the expanded card's height comes from
            // how many rows there are, so a row arriving has to re-frame the
            // window, not only redraw it.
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
        // No screens at all is what a shut lid looks like, and there is nowhere
        // to put a window then.
        guard let metrics = ScreenMetrics.forIsland() else {
            panel?.orderOut(nil)
            return
        }

        let panel = existingPanel(framedTo: metrics.frame)

        let screenRect = islandFrame(in: metrics)

        // The panel's own coordinates start at the screen's corner, which is not
        // the global origin on any display but the main one — and can be negative.
        let localRect = screenRect
            .offsetBy(dx: -metrics.frame.minX, dy: -metrics.frame.minY)

        container.frame = NSRect(origin: .zero, size: metrics.frame.size)
        island.frame = localRect
        island.rootView = IslandView(
            state: store.collapsed,
            buckets: store.buckets,
            isExpanded: isExpanded,
            visibleDrop: currentDrop
        )

        // Set alongside the frame, never separately: this is the only thing
        // stopping the full-screen panel from swallowing every click on the
        // display, so a stale rect is a rect that eats clicks over empty space.
        container.interactiveRects = [localRect]

        // The hover region is in screen coordinates, because that is what the
        // pointer's own position is reported in.
        hover?.updateRegion(screenRect.insetBy(dx: -Self.hoverSlop, dy: -Self.hoverSlop))

        panel.orderFrontRegardless()
    }

    private var isResting: Bool {
        if case .idle = store.collapsed { return true }
        return false
    }

    /// How far the island reaches below the housing right now — the only part of
    /// it that is ever visible, and what the content is laid out inside.
    private var currentDrop: CGFloat {
        if isExpanded { return ExpandedIslandMetrics.drop(for: store.buckets) }
        return isResting ? Self.restingDrop : Self.speakingDrop
    }

    /// Where the island draws for the state it is currently in. Resting is the
    /// housing's own width; anything it has to say gets the wider size and the
    /// expanded card wider still, each grown from the same centre so the island
    /// never appears to slide sideways.
    private func islandFrame(in metrics: ScreenMetrics) -> CGRect {
        let resting = metrics.restingIslandFrame(drop: Self.restingDrop)

        if isExpanded {
            return metrics.islandFrame(
                width: max(resting.width, ExpandedIslandMetrics.width),
                drop: currentDrop
            )
        }

        if isResting { return resting }

        return metrics.islandFrame(
            width: max(resting.width, Self.speakingWidth),
            drop: currentDrop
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
