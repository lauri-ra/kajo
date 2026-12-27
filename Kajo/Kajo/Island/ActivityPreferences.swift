import KajoIsland
import Observation
import SwiftUI

/// Saves which activities are on and in what order. What each one shows is its
/// own feature's business and is saved there.
@Observable
final class ActivityPreferences {
    private(set) var settings: ActivitySettings
    @ObservationIgnored var onChange: (() -> Void)?
    @ObservationIgnored private let activities: [any IslandActivity]
    @ObservationIgnored private let defaults: UserDefaults
    private static let key = "activitySettings.v1"

    init(activities: [any IslandActivity], defaults: UserDefaults = .standard) {
        self.activities = activities
        self.defaults = defaults
        let saved = defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(ActivitySettings.self, from: $0) }
        settings = (saved ?? ActivitySettings()).including(
            activities.map(\.id), startingOff: Set(activities.filter { !$0.isOnByDefault }.map(\.id))
        )
    }

    /// The registered activities in the user's order.
    var ordered: [any IslandActivity] {
        settings.order.compactMap { id in activities.first { $0.id == id } }
    }

    func setEnabled(_ enabled: Bool, for id: ActivityID) {
        edit { if enabled { $0.disabled.remove(id) } else { $0.disabled.insert(id) } }
    }

    /// For a switch. Turning an activity on asks for the permission it lacks.
    func isEnabled(_ activity: any IslandActivity) -> Binding<Bool> {
        Binding {
            self.settings.isEnabled(activity.id)
        } set: {
            self.setEnabled($0, for: activity.id)
            if $0, activity.missingPermission != nil { activity.askForPermission() }
        }
    }

    /// The index counts only the activities on the list.
    func move(_ id: ActivityID, to index: Int) {
        let listed = ordered.map(\.id)
        edit { $0.move(id, to: index, among: listed) }
    }

    private func edit(_ change: (inout ActivitySettings) -> Void) {
        change(&settings)
        if let data = try? JSONEncoder().encode(settings) { defaults.set(data, forKey: Self.key) }
        onChange?()
    }
}

struct ActivitySettingsView: View {
    let preferences: ActivityPreferences

    var body: some View {
        let ordered = preferences.ordered
        SettingsPage {
            Text("Choose what the island can show. When several want to stay visible, the highest one gets the island and the next one a small bubble beside it.")
                .foregroundStyle(.secondary)
            ReorderableRows(ids: ordered.map(\.id), title: { id in
                ordered.first { $0.id == id }?.title ?? ""
            }, move: preferences.move) { id in
                if let activity = ordered.first(where: { $0.id == id }) {
                    Toggle(isOn: preferences.isEnabled(activity)) {
                        HStack(spacing: 6) {
                            // Symbols differ in width, which would misalign the titles.
                            Image(systemName: activity.symbolName).frame(width: 22)
                            Text(activity.title)
                        }
                    }
                    Spacer()
                    MissingPermissionButton(activity: activity, preferences: preferences)
                }
            }
            Text("Drag to reorder, or use the arrows.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}

/// Shown while an activity is on but cannot work yet.
struct MissingPermissionButton: View {
    let activity: any IslandActivity
    let preferences: ActivityPreferences

    var body: some View {
        if preferences.settings.isEnabled(activity.id), let permission = activity.missingPermission {
            Button("Needs \(permission)…") { activity.askForPermission() }
                .buttonStyle(.borderless)
                .foregroundStyle(.orange)
        }
    }
}
