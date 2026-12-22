import AppKit
import KajoAgents
import KajoIsland
import Observation
import SwiftUI

@Observable
final class IslandController {
    struct Display: Identifiable {
        let id: UInt32
        let name: String
    }
    private(set) var displays: [Display] = []
    private(set) var selectedDisplayID: UInt32?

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
    private var reduceMotion = false
    /// A manual external recovery grows from the edge through lip, queue, and
    /// retreat. Automatic notifications continue to use the detached capsule.
    private var recoveringFromEdge = false

    init(store: AttentionStore, settings: NotificationSettings) {
        self.store = store
        self.settings = settings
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
        displayConfigurationChanged()
        hover?.start()
    }

    func showQueue() {
        setExpanded(true)
        hover?.openFromMenu()
    }

    func selectDisplay(_ id: UInt32?) {
        selectedDisplayID = id
        displayConfigurationChanged()
    }

    private func setHoverStage(_ stage: EdgeHoverGate.Stage) {
        switch stage {
        case .hidden: setExpanded(false)
        case .expanded: setExpanded(true)
        case .lip:
            guard metrics?.hasNotch == false else { return }
            recoveringFromEdge = true
            metrics = ScreenMetrics.forIsland(displayID: selectedDisplayID)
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
                metrics = ScreenMetrics.forIsland(displayID: selectedDisplayID)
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
        displays = NSScreen.screens.compactMap { screen in
            ScreenMetrics.screenID(screen).map { Display(id: $0, name: screen.localizedName) }
        }
        if let selectedDisplayID, !displays.contains(where: { $0.id == selectedDisplayID }) {
            self.selectedDisplayID = nil
        }
        let nextMetrics = ScreenMetrics.forIsland(displayID: selectedDisplayID)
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
        reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        layOut(now: .now)
        scheduleClock()
    }

    private func tick() { update(snapshot: store.notifications, arrivals: [], now: .now) }

    private func update(snapshot: NotificationSnapshot, arrivals: Set<String>, now: Date) {
        let oldPhase = presentation.phase
        presentation.update(snapshot: snapshot, arrivals: arrivals, preferences: settings.preferences,
                            now: now, motionDuration: reduceMotion ? 0.16 : TransientPresentation.entranceDuration)
        if presentation.phase == .entering || presentation.phase == .absent { recoveringFromEdge = false }
        if oldPhase == .absent && presentation.phase == .entering {
            metrics = ScreenMetrics.forIsland(displayID: selectedDisplayID)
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
        let panel = existingPanel(framedTo: metrics.frame)
        let notched = metrics.hasNotch
        let expanded = queue.isExpanded
        let phase = presentation.phase
        let lipVisible = phase == .lip
        // Prepare the invisible edge shape while idle so revealing the lip
        // animates down from zero height at the physical screen edge.
        let edgeAttached = notched || recoveringFromEdge || phase == .absent
        let elapsed = now.timeIntervalSince(presentation.phaseStartedAt ?? now)
        let visible = phase != .absent
        let openingCircle = phase == .entering && elapsed < IslandChrome.widenDelay
        let retreating = phase == .exiting
        let compactHeight: CGFloat = notched ? 24 : 36
        let fullWidth = expanded ? ExpandedIslandMetrics.width
            : (lipVisible || recoveringFromEdge ? metrics.recoveryLipFrame.width : max(280, metrics.notchFrame?.width ?? 0))
        let fullHeight = expanded ? min(ExpandedIslandMetrics.drop(for: queue), metrics.frame.height - 120)
            : (lipVisible ? metrics.recoveryLipFrame.height : compactHeight)
        let settled = recoveringFromEdge
            ? metrics.edgeAttachedFrame(width: fullWidth, height: fullHeight)
            : metrics.transientBodyFrame(width: fullWidth, height: fullHeight)
        let topInset = metrics.notchFrame?.height ?? 0
        let offscreen = !visible || (retreating && elapsed >= IslandChrome.retreatTravelDelay)
        let width: CGFloat = reduceMotion ? fullWidth : edgeAttached
            ? (visible && !retreating ? fullWidth : metrics.notchFrame?.width ?? 180)
            : (openingCircle || retreating || !visible ? 36 : fullWidth)
        let height: CGFloat = reduceMotion ? fullHeight : edgeAttached
            ? (visible && !retreating ? fullHeight : 0) : fullHeight
        let offset: CGFloat = edgeAttached ? 0 : (offscreen && !reduceMotion ? -56 : metrics.frame.maxY - settled.maxY)
        let contentVisible = expanded || phase == .notifying
            || (phase == .entering && elapsed >= (reduceMotion ? 0 : IslandChrome.contentRevealDelay))

        // This stage remains fixed even as rows change. Oversized queues scroll.
        let stageWidth = max(ExpandedIslandMetrics.width, metrics.notchFrame?.width ?? 0)
            + 2 * (IslandChrome.shoulder + IslandChrome.shadowMargin)
        let center = metrics.notchFrame?.midX ?? metrics.frame.midX
        container.frame = CGRect(origin: .zero, size: metrics.frame.size)
        let stage = CGRect(x: center - metrics.frame.minX - stageWidth / 2, y: 0,
                           width: stageWidth, height: metrics.frame.height)
        if island.frame != stage { island.frame = stage }
        let view = IslandView(
            state: presentation.headline, queue: queue, bodyWidth: width, bodyHeight: height,
            topInset: topInset, offset: offset, edgeAttached: edgeAttached,
            visible: visible && (!reduceMotion || !retreating), contentVisible: contentVisible,
            reduceMotion: reduceMotion
        )
        if island.rootView != view { island.rootView = view }

        // Motion, shadows, the hidden sensor, and the travel corridor own no clicks.
        let interactive = phase == .notifying || expanded
        let body = interactive || lipVisible || (phase == .entering && contentVisible) ? settled : nil
        container.interactiveRects = interactive ? [settled.offsetBy(dx: -metrics.frame.minX, dy: -metrics.frame.minY)] : []
        panel.ignoresMouseEvents = !interactive
        var regions = [metrics.recoverySensor]
        if let body {
            regions.append(body.insetBy(dx: -4, dy: -4))
            regions.append(metrics.hoverCorridor(to: body))
        }
        let usesEdgeRecovery = !notched && (phase == .absent || recoveringFromEdge)
        hover?.updateRegions(regions, body: body, sensor: metrics.recoverySensor,
                             lip: metrics.recoveryLipFrame, usesEdgeRecovery: usesEdgeRecovery)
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
