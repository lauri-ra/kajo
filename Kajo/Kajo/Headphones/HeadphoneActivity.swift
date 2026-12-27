import KajoHeadphones
import KajoIsland
import SwiftUI

/// Puts headphones that connect or run low on the island. The only type that
/// knows both sides.
final class HeadphoneActivity: IslandActivity {
    let id = ActivityID(rawValue: "headphones")
    let title = "Headphones"
    let symbolName = "headphones"
    let expandedWidth: CGFloat = 0
    private(set) var revision = 0

    private let monitor = HeadphoneMonitor()
    private var watch = HeadphoneWatch()
    private weak var island: IslandController?
    private var wake: Task<Void, Never>?

    /// Kept after the alert ends, so there is something to fade out.
    private var lastShown = HeadphoneDisplay(symbolName: "headphones", name: "", charge: nil) {
        didSet { if lastShown != oldValue { revision += 1 } }
    }

    func start(on island: IslandController) {
        self.island = island
        monitor.onChange = { [weak self] in self?.read() }
    }

    func enabledDidChange(_ isEnabled: Bool) {
        // Starting afresh keeps changes made while switched off from alerting.
        watch = HeadphoneWatch()
        wake?.cancel()
        if isEnabled { monitor.start(); read() } else { monitor.stop() }
    }

    func compactView(for content: IslandPresentation.Content) -> AnyView { AnyView(HeadphoneCompactView(headphones: lastShown)) }
    func expandedView() -> AnyView { AnyView(EmptyView()) }
    func expandedViewDidChange(isOpen: Bool, now: Date) {}

    /// Shows an alert on request, since a low battery is hard to arrange.
    func simulate(isLow: Bool) {
        let example = Headphones(id: "example", name: "Example", appleModel: 0x2024)
        show(isLow ? .low(example, charge: 10) : .connected(example, charge: 85))
    }

    private func read() {
        let now = Date.now, accessories = HeadphoneMonitor.accessories()
        watch.receive(HeadphoneMonitor.connected(), now: now) { $0.charge(in: accessories) }.forEach(show)
        wake?.cancel()
        guard let deadline = watch.nextDeadline else { return }
        wake = Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(0.01, deadline.timeIntervalSinceNow)))
            if !Task.isCancelled { self?.read() }
        }
    }

    private func show(_ event: HeadphoneEvent) {
        let now = Date.now, isLow: Bool
        switch event {
        case .connected(let headphones, let charge):
            lastShown = HeadphoneDisplay(symbolName: headphones.symbolName, name: headphones.name, charge: charge)
            isLow = false
        case .low(let headphones, let charge):
            lastShown = HeadphoneDisplay(symbolName: headphones.symbolName, name: headphones.name, charge: charge)
            isLow = true
        }
        island?.change(now: now) {
            // One identifier for all, so the latest change replaces the one on screen.
            $0.arrive(IslandAlert(id: "headphones", urgency: isLow ? .urgent : .passive, hold: isLow ? 5 : 3,
                                  repeatExtendsHold: true,
                                  layout: .besideNotch(sideWidth: HeadphoneCompactView.sideWidth,
                                                       pillWidth: HeadphoneCompactView.pillWidth)), from: id, now: now)
        }
    }
}
