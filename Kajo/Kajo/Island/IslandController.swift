import AppKit
import KajoIsland
import SwiftUI

/// Owns the window and carries out what `IslandPresentation` decides. It knows
/// activities only by identifier and never what they are about.
final class IslandController {
    private let displays: DisplaySelection
    private let activities: [any IslandActivity]
    private let preferences: ActivityPreferences
    private var presentation: IslandPresentation

    private var panel: NotchPanel?
    private let container = PassthroughContainerView()
    private let island = IslandHostingView(rootView: IslandView())
    private var hover: HoverMonitor?
    private var swipe: SwipeMonitor?
    private var metrics: ScreenMetrics?
    private var wake: Task<Void, Never>?

    // Kept after they close, so there is something to fade out.
    private var lastContent: IslandPresentation.Content?
    private var lastExpanded: ActivityID?
    private var lastSwitcher = IslandSwitcher()
    private var lastBubble: ActivityID?

    /// The bubble while it takes clicks, in the panel's coordinates.
    private var bubbleRegion: CGRect?
    private var isBubbleHovered = false

    /// Everywhere the open island has been since it opened. Switching to a
    /// shorter activity must not leave the pointer outside and close it.
    private var reach: CGRect?

    /// Whether the latest open view replaced another, rather than opening.
    private var isSwitching = false
    private var drawnRevision = -1

    /// Two activities side by side while a swipe moves between them, and shortly after.
    private var swipedPages: PageSwipe?
    private var isFollowingFingers = false
    private var pageRemoval: Task<Void, Never>?

    init(displays: DisplaySelection, activities: [any IslandActivity], preferences: ActivityPreferences) {
        self.displays = displays
        self.activities = activities
        self.preferences = preferences
        presentation = IslandPresentation(settings: preferences.settings)
        hover = HoverMonitor(onChange: { [weak self] stage in
            self?.setHoverStage(stage)
        }, onHover: { [weak self] inside in
            self?.change { $0.setHovered(inside, now: $1) }
        }, onOutsideClick: { [weak self] in
            guard let self, [.expanded, .peek].contains(presentation.phase) else { return }
            hover?.reset()
            change { $0.close(now: $1) }
        })
        hover?.onSample = { [weak self] in
            guard let self else { return }
            updateClickThrough()
            if isPointerOnBubble != isBubbleHovered { draw(now: .now) }
        }
        swipe = SwipeMonitor(isActive: { [weak self] event in
            guard let self else { return false }
            return presentation.phase == .expanded && event.window === panel && hover?.isPointerInside == true
        }, onMove: { [weak self] in self?.follow(&$0) }, onEnd: { [weak self] in self?.endSwipe($0) })
    }

    func start() {
        NotificationCenter.default.addObserver(self, selector: #selector(displayConfigurationChanged),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(displayConfigurationChanged),
            name: NSWorkspace.didWakeNotification, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(displayConfigurationChanged),
            name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
        container.addSubview(island)
        preferences.onChange = { [weak self] in
            guard let self else { return }
            let before = presentation.settings, after = preferences.settings
            change { $0.apply(after, now: $1) }
            for activity in activities where before.isEnabled(activity.id) != after.isEnabled(activity.id) {
                activity.enabledDidChange(after.isEnabled(activity.id))
            }
        }
        displays.onChange = { [weak self] in self?.displayConfigurationChanged() }
        displayConfigurationChanged()
        hover?.start()
        swipe?.start()
        for activity in activities { activity.enabledDidChange(preferences.settings.isEnabled(activity.id)) }
    }

    /// Opens an activity on request, such as from the menu.
    func expand(_ id: ActivityID) {
        change { $0.expand(id, now: $1) }
        if presentation.phase == .expanded { hover?.openFromMenu() }
    }

    /// Clears an activity off the island once the user has acted on it. The pointer
    /// is still there, so hovering must not open anything until it leaves.
    func dismiss(_ id: ActivityID) {
        hover?.reset()
        change {
            $0.withdrawAlert(from: id, now: $1)
            $0.close(now: $1)
        }
    }

    /// The one way to change what the island shows. Group related changes in a
    /// single call so they are drawn once.
    func change(now: Date = .now, _ edit: (inout IslandPresentation) -> Void) {
        change(now: now) { presentation, _ in edit(&presentation) }
    }

    var canShowAlerts: Bool { presentation.canShowAlerts }

    /// For when an activity looks different but nothing else about it changed.
    func redraw() { change { _ in } }

    private func change(now: Date = .now, _ edit: (inout IslandPresentation, Date) -> Void) {
        let before = presentation
        edit(&presentation, now)
        presentation.advance(to: now)
        guard presentation != before || revision != drawnRevision else { return }
        apply(from: before, now: now)
    }

    private func apply(from before: IslandPresentation, now: Date) {
        let old = before.expansion?.activity, new = presentation.expansion?.activity
        if old != new {
            // Sliding pages need no fade as well.
            isSwitching = old != nil && new != nil && swipedPages == nil
            if let old { activity(old)?.expandedViewDidChange(isOpen: false, now: now) }
            if let new { activity(new)?.expandedViewDidChange(isOpen: true, now: now) }
        }
        draw(now: now)
        scheduleWake(after: now)
    }

    private func setHoverStage(_ stage: EdgeHoverGate.Stage) {
        switch stage {
        case .hidden:
            change { $0.close(now: $1) }
        case .expanded:
            guard let target = presentation.hoverTarget else { return }
            change { $0.expand(target, now: $1) }
        case .peek:
            change { $0.showPeek(now: $1) }
        }
    }

    @objc private func displayConfigurationChanged(_ notification: Notification? = nil) {
        displays.refresh()
        let nextMetrics = displays.metrics
        // Also sent when the menu bar hides itself or another display changes,
        // which must not close the island or restart a hover.
        if notification?.name == NSApplication.didChangeScreenParametersNotification,
           metrics != nil, metrics == nextMetrics { return }
        hover?.reset()
        metrics = nextMetrics
        let before = presentation, now = Date.now
        presentation.apply(NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? .reduced : .standard)
        presentation.cancel(now: now)
        apply(from: before, now: now)
    }

    /// Sleeps until something is due instead of polling. Settled content is due
    /// for nothing, so it costs nothing.
    private func scheduleWake(after now: Date) {
        wake?.cancel()
        guard let deadline = presentation.nextDeadline(after: now) else { wake = nil; return }
        wake = Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(0.001, deadline.timeIntervalSinceNow)), tolerance: .milliseconds(5))
            guard !Task.isCancelled, let self else { return }
            let before = presentation, now = Date.now
            presentation.advance(to: now)
            apply(from: before, now: now)
        }
    }
}

// MARK: - Swiping

private extension IslandController {
    func follow(_ gate: inout SwipeGate) {
        guard presentation.phase == .expanded, let from = presentation.expansion?.activity else { return }
        let size = presentation.expandedSize(of: from) ?? presentation.expansion?.content.size ?? .zero
        let to = presentation.switchTarget(gate.direction).flatMap { id in
            presentation.expandedSize(of: id).map { (id: id, size: $0) }
        }
        let pages = PageSwipe(from: from, size: size, to: to, direction: gate.direction, travel: gate.travel)
        if to != nil, gate.passesPoint(over: pages.distance) {
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        }
        pageRemoval?.cancel()
        swipedPages = pages
        isFollowingFingers = true
        draw(now: .now)
    }

    func endSwipe(_ switches: (CGFloat) -> Bool) {
        guard let pages = swipedPages, isFollowingFingers else { return }
        isFollowingFingers = false
        let isSwitching = pages.to != nil && switches(pages.distance)
        if presentation.motion.isReduced { swipedPages = nil } else { swipedPages = pages.finished(switching: isSwitching) }
        if isSwitching, let to = pages.to { change { $0.expand(to, now: $1) } } else { draw(now: .now) }
        // Once they have stopped, the page out of sight can go.
        pageRemoval = Task { [weak self] in
            try? await Task.sleep(for: IslandChrome.settling)
            guard !Task.isCancelled, let self else { return }
            swipedPages = nil
            draw(now: .now)
        }
    }

    /// Something else can close the island or open another activity in the middle of a swipe.
    func dropOutdatedPages() {
        guard let pages = swipedPages else { return }
        let open = presentation.expansion?.activity
        if open == nil || (open != pages.from && open != pages.to) {
            swipedPages = nil
            isFollowingFingers = false
        }
    }
}

// MARK: - Drawing

private extension IslandController {

    var revision: Int { activities.reduce(0) { $0 + $1.revision } }

    func activity(_ id: ActivityID) -> (any IslandActivity)? { activities.first { $0.id == id } }

    func draw(now: Date) {
        drawnRevision = revision
        dropOutdatedPages()
        // With Reduce Motion nothing slides, and letting go fades as the buttons do.
        let pages = presentation.motion.isReduced ? nil : swipedPages
        guard let metrics else {
            panel?.orderOut(nil)
            container.interactiveRects = []
            bubbleRegion = nil
            hover?.updateRegions([], body: nil, usesEdgeRecovery: false)
            return
        }
        if let content = presentation.content { lastContent = content }
        if let open = presentation.expansion?.activity {
            lastExpanded = open
            lastSwitcher = switcher(selecting: open)
        }

        let layout = IslandLayout(
            on: metrics,
            phase: presentation.phase,
            elapsed: now.timeIntervalSince(presentation.phaseStartedAt ?? now),
            motion: presentation.motion,
            compact: presentation.content?.layout,
            expandedSize: pages?.size ?? presentation.expansion?.content.size ?? .zero,
            showsSwitcher: lastSwitcher.isShown,
            maxExpandedWidth: activities.map(\.expandedWidth).max() ?? 0,
            hasBubble: presentation.bubble != nil
        )
        if let bubble = presentation.bubble { lastBubble = bubble }
        bubbleRegion = layout.bubbleClickRegion
        let panel = existingPanel(framedTo: metrics.frame)
        container.frame = CGRect(origin: .zero, size: metrics.frame.size)
        if island.frame != layout.stage { island.frame = layout.stage }
        isBubbleHovered = isPointerOnBubble
        let view = IslandView(
            layout: layout,
            isExpanded: presentation.phase == .expanded,
            reduceMotion: presentation.motion.isReduced,
            increasesContrast: NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast,
            isCompactShown: presentation.content != nil,
            compact: compactSlot,
            compactFrame: lastContent.map { IslandLayout.compactFrame(of: $0.layout, on: metrics) } ?? .zero,
            expanded: expandedSlot,
            isSwitching: isSwitching,
            switcher: lastSwitcher,
            pages: pages,
            secondPage: secondPage(of: pages),
            isFollowingFingers: isFollowingFingers && pages != nil,
            bubble: bubbleSlot,
            isBubbleShown: presentation.bubble != nil,
            isBubbleHovered: isBubbleHovered
        )
        if island.rootView != view { island.rootView = view }

        container.interactiveRects = [layout.clickRegion, layout.bubbleClickRegion].compactMap { $0 }
        updateClickThrough()
        reach = presentation.phase == .expanded ? layout.hoverBody.map { $0.union(reach ?? $0) } : nil
        hover?.updateRegions(layout.hoverRegions + (reach.map { [$0] } ?? []), body: layout.hoverBody,
                             sensor: metrics.recoverySensor, peek: metrics.peekFrame,
                             usesEdgeRecovery: layout.usesEdgeRecovery)
        if !panel.isVisible { panel.orderFrontRegardless() }
    }

    /// The panel covers the whole screen, and once it accepts clicks macOS gives it
    /// every one of them, even where it is empty. So it accepts them only while the
    /// pointer is on the island, or while a drag that began there continues.
    func updateClickThrough() {
        guard let panel else { return }
        let point = panel.convertPoint(fromScreen: NSEvent.mouseLocation)
        let accepts = !container.interactiveRects.isEmpty
            && (hover?.isPressing == true || container.interactiveRects.contains { $0.contains(point) })
        if panel.ignoresMouseEvents == accepts { panel.ignoresMouseEvents = !accepts }
    }

    var isPointerOnBubble: Bool {
        guard let panel, let bubbleRegion else { return false }
        return bubbleRegion.contains(panel.convertPoint(fromScreen: NSEvent.mouseLocation))
    }

    var bubbleSlot: IslandSlot {
        guard let id = lastBubble, let activity = activity(id) else { return IslandSlot() }
        let view = BubbleButton(title: activity.title, content: activity.bubbleView()) { [weak self] in
            guard let self else { return }
            change { $0.selectBubble(id, now: $1) }
            if presentation.phase == .expanded {
                hover?.openFromMenu()
            } else {
                // The island may now be wider and reach under the pointer. It must not
                // open until the pointer has left and come back.
                hover?.reset()
            }
        }
        return IslandSlot(activity: id, revision: activity.revision, view: AnyView(view))
    }

    var compactSlot: IslandSlot {
        guard let content = lastContent, let activity = activity(content.activity) else { return IslandSlot() }
        return IslandSlot(activity: activity.id, revision: activity.revision, width: 0,
                          view: activity.compactView(for: content))
    }

    /// Before anything opens, holds what hovering would open, so its rows are
    /// laid out before the shape grows around them.
    var expandedSlot: IslandSlot {
        expandedSlot(presentation.expansion?.activity ?? lastExpanded ?? presentation.hoverTarget)
    }

    /// The page of a swipe that is not the open one: the one coming in, and after the
    /// switch the one that left.
    func secondPage(of pages: PageSwipe?) -> IslandSlot? {
        guard let pages, let to = pages.to else { return nil }
        return expandedSlot(presentation.expansion?.activity == to ? pages.from : to)
    }

    func expandedSlot(_ id: ActivityID?) -> IslandSlot {
        guard let id, let activity = activity(id) else { return IslandSlot() }
        return IslandSlot(activity: id, revision: activity.revision, width: activity.expandedWidth,
                          view: activity.expandedView())
    }

    func switcher(selecting open: ActivityID) -> IslandSwitcher {
        IslandSwitcher(
            items: presentation.switcherActivities.compactMap { activity($0) }.map {
                IslandSwitcher.Item(id: $0.id, title: $0.title, symbolName: $0.symbolName)
            },
            selected: open,
            select: { [weak self] id in self?.change { $0.expand(id, now: $1) } }
        )
    }

    func existingPanel(framedTo frame: CGRect) -> NotchPanel {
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
