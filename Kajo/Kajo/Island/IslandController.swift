import AppKit
import KajoAgents
import KajoIsland
import SwiftUI

final class IslandController {
    private let displays: DisplaySelection
    private let store: AttentionStore
    private let settings: NotificationSettings
    private var panel: NotchPanel?
    private let container = PassthroughContainerView()
    private let island: NSHostingView<IslandView>
    private var hover: HoverMonitor?
    private var queue = ExpandedQueue()
    private var presentation = TransientPresentation()
    private var metrics: ScreenMetrics?
    private var ticker: Task<Void, Never>?
    private var motion = IslandMotion.standard
    /// A manual external recovery grows from the edge through lip, queue, and
    /// retreat. Automatic notifications continue to use the detached capsule.
    private var recoveringFromEdge = false

    init(store: AttentionStore, settings: NotificationSettings, displays: DisplaySelection) {
        self.store = store
        self.settings = settings
        self.displays = displays
        island = NSHostingView(rootView: IslandView(
            state: .idle, queue: ExpandedQueue(), bodyWidth: 36, bodyHeight: 36,
            topInset: 0, offset: -56, edgeAttached: false, visible: false,
            contentVisible: false, reduceMotion: false
        ))
        hover = HoverMonitor(onChange: { [weak self] stage in
            self?.setHoverStage(stage)
        }, onHover: { [weak self] inside in
            self?.presentation.setHovered(inside, now: .now)
        }, onOutsideClick: { [weak self] in
            guard let self, self.queue.isExpanded || self.presentation.phase == .lip else { return }
            self.hover?.reset()
            self.setExpanded(false)
        })
    }

    func start() {
        NotificationCenter.default.addObserver(self, selector: #selector(displayConfigurationChanged),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(displayConfigurationChanged),
            name: NSWorkspace.didWakeNotification, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(displayConfigurationChanged),
            name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
        container.addSubview(island)
        store.onChange = { [weak self] snapshot, arrivals, now in
            self?.update(snapshot: snapshot, arrivals: arrivals, now: now)
        }
        settings.onChange = { [weak self] in self?.tick() }
        displays.onChange = { [weak self] in self?.displayConfigurationChanged() }
        displayConfigurationChanged()
        hover?.start()
    }

    func showQueue() {
        setExpanded(true)
        hover?.openFromMenu()
    }

    private func setHoverStage(_ stage: EdgeHoverGate.Stage) {
        switch stage {
        case .hidden: setExpanded(false)
        case .expanded: setExpanded(true)
        case .lip:
            guard metrics?.hasNotch == false else { return }
            recoveringFromEdge = true
            metrics = displays.metrics
            presentation.showLip(now: .now)
            layOut(now: .now)
            scheduleClock()
        }
    }

    private func setExpanded(_ expanded: Bool) {
        guard expanded != queue.isExpanded || (!expanded && presentation.phase == .lip) else { return }
        let now = Date.now
        if expanded {
            // Freeze the menu-bar anchor for this interaction.
            if presentation.phase != .lip {
                metrics = displays.metrics
            }
            presentation.openQueue(now: now)
        } else {
            presentation.closeQueue(now: now)
        }
        queue.update(buckets: store.buckets, isExpanded: expanded)
        layOut(now: now)
        scheduleClock()
    }

    @objc private func displayConfigurationChanged(_ notification: Notification? = nil) {
        displays.refresh()
        let nextMetrics = displays.metrics
        // Auto-hide changes visibleFrame as the pointer reaches the sensor.
        // Preserve an in-progress dwell, and freeze any visible presentation's
        // anchor. Only physical geometry changes should reset the hover gate.
        if notification?.name == NSApplication.didChangeScreenParametersNotification,
           let metrics, let nextMetrics,
           metrics.frame == nextMetrics.frame, metrics.notchFrame == nextMetrics.notchFrame {
            if presentation.phase == .absent {
                self.metrics = nextMetrics
                layOut(now: .now)
            }
            return
        }
        presentation.cancel()
        recoveringFromEdge = false
        hover?.reset()
        queue.update(buckets: store.buckets, isExpanded: false)
        metrics = nextMetrics
        motion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? .reduced : .standard
        layOut(now: .now)
        scheduleClock()
    }

    private func tick() { update(snapshot: store.notifications, arrivals: [], now: .now) }

    private func update(snapshot: NotificationSnapshot, arrivals: Set<String>, now: Date) {
        let oldPhase = presentation.phase
        presentation.update(snapshot: snapshot, arrivals: arrivals, preferences: settings.preferences,
                            now: now, motionDuration: motion.entrance)
        if presentation.phase == .entering || presentation.phase == .absent { recoveringFromEdge = false }
        if oldPhase == .absent && presentation.phase == .entering {
            metrics = displays.metrics
        }
        queue.update(buckets: store.buckets, isExpanded: presentation.phase == .expanded)
        layOut(now: now)
        scheduleClock()
    }

    private func scheduleClock() {
        guard presentation.needsClock else { ticker?.cancel(); ticker = nil; return }
        guard ticker == nil else { return }
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(20))
                guard !Task.isCancelled, let self else { return }
                tick()
            }
        }
    }

    private func layOut(now: Date) {
        guard let metrics else {
            panel?.orderOut(nil)
            container.interactiveRects = []
            hover?.updateRegions([], body: nil, usesEdgeRecovery: false)
            return
        }
        let layout = IslandLayout(
            on: metrics,
            phase: IslandPresentation.Phase(presentation.phase),
            elapsed: now.timeIntervalSince(presentation.phaseStartedAt ?? now),
            motion: motion,
            expandedSize: CGSize(width: ExpandedIslandMetrics.width, height: ExpandedIslandMetrics.drop(for: queue)),
            maxExpandedWidth: ExpandedIslandMetrics.width,
            growsFromEdge: recoveringFromEdge
        )
        let panel = existingPanel(framedTo: metrics.frame)
        container.frame = CGRect(origin: .zero, size: metrics.frame.size)
        if island.frame != layout.stage { island.frame = layout.stage }
        let view = IslandView(
            state: presentation.headline, queue: queue,
            bodyWidth: layout.bodySize.width, bodyHeight: layout.bodySize.height,
            topInset: layout.topInset, offset: layout.offset, edgeAttached: layout.isEdgeAttached,
            visible: layout.isVisible, contentVisible: layout.isContentVisible, reduceMotion: motion.isReduced
        )
        if island.rootView != view { island.rootView = view }

        container.interactiveRects = layout.clickRegion.map { [$0] } ?? []
        panel.ignoresMouseEvents = layout.clickRegion == nil
        hover?.updateRegions(layout.hoverRegions, body: layout.hoverBody, sensor: metrics.recoverySensor,
                             lip: metrics.recoveryLipFrame, usesEdgeRecovery: layout.usesEdgeRecovery)
        if !panel.isVisible { panel.orderFrontRegardless() }
    }

    private func existingPanel(framedTo frame: CGRect) -> NotchPanel {
        if let panel {
            if panel.frame != frame { panel.setFrame(frame, display: true) }
            return panel
        }
        let panel = NotchPanel(contentRect: frame)
        panel.contentView = container
        self.panel = panel
        return panel
    }
}

/// Bridges the old presentation to the shared layout until agents use
/// `IslandPresentation` directly.
private extension IslandPresentation.Phase {
    init(_ phase: TransientPresentation.Phase) {
        self = switch phase {
        case .absent: .absent
        case .entering: .entering
        case .notifying: .compact
        case .lip: .lip
        case .expanded: .expanded
        case .exiting: .exiting
        }
    }
}
