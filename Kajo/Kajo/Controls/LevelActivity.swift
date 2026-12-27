import AppKit
import KajoControls
import KajoIsland
import Observation
import SwiftUI

/// Shows a level changed from the keyboard, in place of the macOS display. Volume
/// and brightness are one of these each, so either can be off, or break, alone.
@Observable
final class LevelActivity: IslandActivity {
    let id: ActivityID
    let title: String
    let symbolName: String
    let permission: String?
    let expandedWidth: CGFloat = 0
    let isOnByDefault = false
    private(set) var missingPermission: String?

    @ObservationIgnored private(set) var revision = 0
    @ObservationIgnored private weak var island: IslandController?
    @ObservationIgnored private var isEnabled = false
    @ObservationIgnored private let keys: any LevelKeys

    /// Changes the level. Nil if it could not.
    @ObservationIgnored private let change: (ControlKey, _ isFine: Bool) -> LevelDisplay?

    /// Kept after the alert ends, so there is something to fade out.
    @ObservationIgnored private var lastShown: LevelDisplay {
        didSet { if lastShown != oldValue { revision += 1 } }
    }

    private init(id: String, title: String, symbolName: String, permission: String? = nil, keys: any LevelKeys, idle: LevelDisplay,
                 change: @escaping (ControlKey, _ isFine: Bool) -> LevelDisplay?) {
        self.id = ActivityID(rawValue: id)
        self.title = title
        self.symbolName = symbolName
        self.permission = permission
        self.keys = keys
        self.change = change
        lastShown = idle
        keys.onPress = { [weak self] in self?.press($0, isFine: $1) ?? false }
    }

    static func volume() -> LevelActivity {
        LevelActivity(id: "volume", title: "Volume", symbolName: "speaker.wave.2.fill",
                      permission: "Needs the Accessibility permission.",
                      keys: ControlKeyTap(keys: [.volumeUp, .volumeDown, .mute]), idle: .volume(0)) { key, isFine in
            guard let device = OutputDevice.current, let old = device.volume,
                  let next = old.pressing(key, isFine: isFine), device.apply(next, from: old) else { return nil }
            return .volume(next.audible)
        }
    }

    static func brightness() -> LevelActivity {
        LevelActivity(id: "brightness", title: "Brightness", symbolName: "sun.max.fill",
                      keys: BrightnessKeys(), idle: .brightness(0)) { key, isFine in
            DisplayBrightness.nearest?.press(key, isFine: isFine).map { .brightness($0) }
        }
    }

    func start(on island: IslandController) {
        self.island = island
        // The introduction shows what is missing before anything is switched on.
        followPermission()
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

    func askForPermission() { keys.askForPermission() }

    func compactView(for content: IslandPresentation.Content) -> AnyView { AnyView(LevelCompactView(level: lastShown)) }
    func expandedView() -> AnyView { AnyView(EmptyView()) }
    func expandedViewDidChange(isOpen: Bool, now: Date) {}

    private func followPermission() {
        missingPermission = keys.missingPermission
        if isEnabled, missingPermission == nil { keys.start() } else { keys.stop() }
    }

    private func press(_ key: ControlKey, isFine: Bool) -> Bool {
        guard let island else { return false }
        // With no room to show the change, macOS does it if it can still get the key.
        // If not, a change that is not shown beats a dead key.
        let canShow = island.canShowAlerts
        guard canShow || !keys.passesOnUnhandledKeys, let next = change(key, isFine) else { return false }
        lastShown = next
        guard canShow else { return true }
        let now = Date.now
        island.change(now: now) {
            $0.arrive(IslandAlert(id: id.rawValue, urgency: .immediate, hold: 1.5, repeatExtendsHold: true,
                                  layout: .besideNotch(sideWidth: LevelCompactView.sideWidth,
                                                       pillWidth: LevelCompactView.pillWidth)), from: id, now: now)
        }
        return true
    }
}
