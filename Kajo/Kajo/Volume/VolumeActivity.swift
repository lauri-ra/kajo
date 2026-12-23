import AppKit
import KajoIsland
import KajoVolume
import Observation
import SwiftUI

/// Shows the volume on the island in place of the macOS display. The only type
/// that knows both sides.
@Observable
final class VolumeActivity: IslandActivity {
    let id = ActivityID(rawValue: "volume")
    let title = "Volume"
    let symbolName = "speaker.wave.2.fill"
    let expandedWidth: CGFloat = 0
    let isOnByDefault = false
    private(set) var missingPermission: String?

    @ObservationIgnored private(set) var revision = 0
    @ObservationIgnored private weak var island: IslandController?
    @ObservationIgnored private var isEnabled = false
    @ObservationIgnored private lazy var tap = VolumeKeyTap { [weak self] in self?.press($0, $1) ?? false }

    /// Kept after the alert ends, so there is something to fade out.
    @ObservationIgnored private var lastShown = VolumeLevel(level: 0, isMuted: false) {
        didSet { if lastShown != oldValue { revision += 1 } }
    }

    func start(on island: IslandController) {
        self.island = island
        // Sent when any app gains or loses the permission. The answer can still be
        // the old one at that moment.
        DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("com.apple.accessibility.api"), object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(500))
                self?.followPermission()
            }
        }
    }

    func enabledDidChange(_ isEnabled: Bool) {
        self.isEnabled = isEnabled
        followPermission()
    }

    func askForPermission() { VolumeKeyTap.askForPermission() }

    func compactView(for content: IslandPresentation.Content) -> AnyView { AnyView(VolumeCompactView(volume: lastShown)) }
    func expandedView() -> AnyView { AnyView(EmptyView()) }
    func expandedViewDidChange(isOpen: Bool, now: Date) {}

    private func followPermission() {
        missingPermission = VolumeKeyTap.isAllowed ? nil : "Accessibility"
        if isEnabled, missingPermission == nil { tap.start() } else { tap.stop() }
    }

    /// Leaves the key to macOS whenever Kajo could not do or show the change.
    private func press(_ key: VolumeKey, _ modifiers: NSEvent.ModifierFlags) -> Bool {
        let held = modifiers.intersection([.shift, .option, .control, .command])
        // Shift and Option together mean small steps. Other combinations have
        // meanings of their own, such as opening the sound settings.
        guard held.isEmpty || held == [.shift, .option],
              let island, island.canShowAlerts,
              let device = OutputDevice.current, let old = device.volume else { return false }
        let next = old.pressing(key, isFine: !held.isEmpty)
        guard device.apply(next, from: old) else { return false }
        lastShown = next
        let now = Date.now
        island.change(now: now) {
            $0.arrive(IslandAlert(id: "volume", urgency: .immediate, hold: 1.5, repeatExtendsHold: true,
                                  layout: .besideNotch(sideWidth: VolumeCompactView.sideWidth)), from: id, now: now)
        }
        return true
    }
}
