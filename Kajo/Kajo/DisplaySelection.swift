import AppKit
import ColorSync
import KajoIsland
import Observation

/// Which display the island lives on. The choice is saved and kept while that
/// display is away, so the island returns to it.
@Observable
final class DisplaySelection {
    struct Display: Identifiable {
        let id: UInt32
        let name: String

        /// Stays the same when the display is connected again, unlike `id`.
        fileprivate let uuid: String?
    }

    private(set) var available: [Display] = []
    @ObservationIgnored var onChange: (() -> Void)?

    /// Nil follows the system's main display.
    private var chosenUUID: String?
    @ObservationIgnored private let defaults: UserDefaults
    private static let key = "chosenDisplay.v1"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        chosenUUID = defaults.string(forKey: Self.key)
    }

    /// Nil also while the chosen display is not connected.
    var selectedID: UInt32? {
        guard let chosenUUID else { return nil }
        return available.first { $0.uuid == chosenUUID }?.id
    }

    var metrics: ScreenMetrics? { ScreenMetrics.forIsland(displayID: selectedID) }

    func select(_ id: UInt32?) {
        chosenUUID = available.first { $0.id == id }?.uuid
        defaults.set(chosenUUID, forKey: Self.key)
        onChange?()
    }

    /// Call at the start and when displays change.
    func refresh() {
        available = NSScreen.screens.compactMap { screen in
            ScreenMetrics.screenID(screen).map { Display(id: $0, name: screen.localizedName, uuid: Self.uuid(of: $0)) }
        }
    }

    private static func uuid(of id: CGDirectDisplayID) -> String? {
        guard let uuid = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue() else { return nil }
        return CFUUIDCreateString(nil, uuid) as String?
    }
}
