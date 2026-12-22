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
        settings = (saved ?? ActivitySettings()).including(activities.map(\.id))
    }

    /// The registered activities in the user's order.
    var ordered: [any IslandActivity] {
        settings.order.compactMap { id in activities.first { $0.id == id } }
    }

    func setEnabled(_ enabled: Bool, for id: ActivityID) {
        edit { if enabled { $0.disabled.remove(id) } else { $0.disabled.insert(id) } }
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
        VStack(alignment: .leading, spacing: 16) {
            Text("Activities").font(.title2.bold())
            Text("Choose what the island can show. When several want to stay visible, the highest one wins.")
                .foregroundStyle(.secondary)
            Text("Drag to reorder, or use the arrow buttons.")
                .font(.caption).foregroundStyle(.secondary)

            ForEach(Array(ordered.enumerated()), id: \.element.id) { index, activity in
                row(activity, at: index, isLast: index == ordered.count - 1)
                    .padding(10)
                    .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 8))
                    .draggable(activity.id.rawValue)
                    .dropDestination(for: String.self) { values, _ in
                        guard let moved = ordered.first(where: { $0.id.rawValue == values.first }) else { return false }
                        preferences.move(moved.id, to: index)
                        return true
                    }
            }
        }
        .padding(24)
        .frame(width: 570)
    }

    private func row(_ activity: any IslandActivity, at index: Int, isLast: Bool) -> some View {
        HStack {
            Image(systemName: "line.3.horizontal").foregroundStyle(.tertiary)
                .accessibilityHidden(true)
            Toggle(isOn: Binding(get: {
                preferences.settings.isEnabled(activity.id)
            }, set: { preferences.setEnabled($0, for: activity.id) })) {
                Label(activity.title, systemImage: activity.symbolName)
            }
            Spacer()
            Button { preferences.move(activity.id, to: index - 1) } label: { Image(systemName: "chevron.up") }
                .disabled(index == 0)
                .accessibilityLabel("Move \(activity.title) up")
            Button { preferences.move(activity.id, to: index + 1) } label: { Image(systemName: "chevron.down") }
                .disabled(isLast)
                .accessibilityLabel("Move \(activity.title) down")
        }
    }
}
