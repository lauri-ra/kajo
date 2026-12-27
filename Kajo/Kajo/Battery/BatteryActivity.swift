import KajoBattery
import KajoIsland
import SwiftUI

/// Puts battery alerts on the island. The only type that knows both sides.
final class BatteryActivity: IslandActivity {
    let id = ActivityID(rawValue: "battery")
    let title = "Battery"
    let symbolName = "battery.75percent"
    let expandedWidth: CGFloat = 0
    private(set) var revision = 0

    private let monitor = BatteryMonitor()
    private var watch = BatteryWatch()
    private weak var island: IslandController?

    /// Kept after the alert ends, so there is something to fade out.
    private var lastShown = BatteryDisplay(event: .unplugged, percent: 100, isCharging: false) {
        didSet { if lastShown != oldValue { revision += 1 } }
    }

    func start(on island: IslandController) {
        self.island = island
        monitor.onReading = { [weak self] in self?.receive($0) }
    }

    func enabledDidChange(_ isEnabled: Bool) {
        // Starting afresh keeps changes made while switched off from alerting.
        watch = BatteryWatch()
        if isEnabled { monitor.start() } else { monitor.stop() }
    }

    func compactView(for content: IslandPresentation.Content) -> AnyView { AnyView(BatteryCompactView(battery: lastShown)) }
    func expandedView() -> AnyView { AnyView(EmptyView()) }
    func expandedViewDidChange(isOpen: Bool, now: Date) {}

    /// Shows an alert on request, since a low battery is hard to arrange.
    func simulate(_ event: BatteryEvent) {
        show(BatteryDisplay(event: event, percent: event == .low ? 20 : 64, isCharging: event == .pluggedIn))
    }

    private func receive(_ reading: BatteryReading?) {
        let event = watch.receive(reading)
        guard let reading else { return }
        if let event {
            show(BatteryDisplay(event: event, percent: reading.percent, isCharging: reading.isCharging))
        } else {
            // Charging is often reported a moment after the cable.
            island?.change {
                guard $0.hasAlert(from: id) else { return }
                lastShown.percent = reading.percent
                lastShown.isCharging = reading.isCharging
            }
        }
    }

    private func show(_ display: BatteryDisplay) {
        let now = Date.now
        lastShown = display
        island?.change(now: now) {
            // One identifier for all, so the latest change replaces the one on screen.
            $0.arrive(IslandAlert(id: "battery", urgency: display.event == .low ? .urgent : .passive,
                                  hold: display.event == .low ? 5 : 3, repeatExtendsHold: true,
                                  layout: .besideNotch(sideWidth: BatteryCompactView.sideWidth,
                                                       pillWidth: BatteryCompactView.pillWidth)), from: id, now: now)
        }
    }
}
