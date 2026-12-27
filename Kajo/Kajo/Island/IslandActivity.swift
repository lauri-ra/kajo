import KajoIsland
import SwiftUI

/// What a feature provides to appear on the island. The feature sends its
/// alerts and content through `IslandController.change`; the island asks back
/// only for views, and tells it when its expanded view opens or closes.
protocol IslandActivity: AnyObject {
    var id: ActivityID { get }

    /// How the switcher shows this activity. The symbol is an SF Symbol name.
    var title: String { get }
    var symbolName: String { get }

    /// What the introduction says about a permission macOS will ask for, if any.
    var permission: String? { get }

    /// Changes whenever a view would look different, so the island can skip
    /// redrawing. The views themselves cannot be compared.
    var revision: Int { get }

    /// The widest this activity ever expands. Zero if it does not.
    var expandedWidth: CGFloat { get }

    /// Off for an activity that takes over something macOS does itself.
    var isOnByDefault: Bool { get }

    /// The name of a macOS permission it cannot work without, while that is missing.
    var missingPermission: String? { get }
    func askForPermission()

    /// Called at launch and whenever the user switches the activity on or off,
    /// so it can stop work nobody will see.
    func enabledDidChange(_ isEnabled: Bool)

    func compactView(for content: IslandPresentation.Content) -> AnyView

    /// One small live thing for the round bubble, when another activity has the island.
    func bubbleView() -> AnyView
    func expandedView() -> AnyView
    func expandedViewDidChange(isOpen: Bool, now: Date)
}

extension IslandActivity {
    var isOnByDefault: Bool { true }
    var permission: String? { nil }
    var missingPermission: String? { nil }
    func askForPermission() {}
    func enabledDidChange(_ isEnabled: Bool) {}

    /// Only asked of activities with ongoing content, and few have any.
    func bubbleView() -> AnyView { AnyView(EmptyView()) }
}

/// One activity's view with enough identity to tell whether it changed.
struct IslandSlot: Equatable {
    var activity: ActivityID?
    var revision = 0
    var width: CGFloat = 0
    var view = AnyView(EmptyView())

    static func == (a: Self, b: Self) -> Bool {
        a.activity == b.activity && a.revision == b.revision && a.width == b.width
    }
}
