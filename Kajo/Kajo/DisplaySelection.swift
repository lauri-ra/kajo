import AppKit
import KajoIsland
import Observation

/// Which display the island lives on. The choice lasts for the current run.
@Observable
final class DisplaySelection {
    struct Display: Identifiable {
        let id: UInt32
        let name: String
    }

    private(set) var available: [Display] = []

    /// Nil follows the system's main display.
    private(set) var selectedID: UInt32?
    @ObservationIgnored var onChange: (() -> Void)?

    /// Read fresh every time, because an auto-hiding menu bar changes it.
    var metrics: ScreenMetrics? { ScreenMetrics.forIsland(displayID: selectedID) }

    func select(_ id: UInt32?) {
        selectedID = id
        onChange?()
    }

    /// Call when displays change. Falls back when the chosen one has gone.
    func refresh() {
        available = NSScreen.screens.compactMap { screen in
            ScreenMetrics.screenID(screen).map { Display(id: $0, name: screen.localizedName) }
        }
        if let selectedID, !available.contains(where: { $0.id == selectedID }) { self.selectedID = nil }
    }
}
