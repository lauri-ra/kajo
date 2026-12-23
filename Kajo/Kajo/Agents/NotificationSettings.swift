import Foundation
import KajoAgents
import Observation
import SwiftUI

@Observable
final class NotificationSettings {
    private(set) var preferences: NotificationPreferences
    var onChange: (() -> Void)?
    private let defaults: UserDefaults
    private static let key = "notificationPreferences.v1"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        preferences = .restored(from: defaults.data(forKey: Self.key))
    }

    func edit(_ change: (inout NotificationPreferences) -> Void) {
        var next = preferences
        change(&next)
        preferences = next.validated
        if let data = try? JSONEncoder().encode(preferences) { defaults.set(data, forKey: Self.key) }
        onChange?()
    }

    func move(_ category: NotificationCategory, to index: Int) {
        edit { value in
            value.order.removeAll { $0 == category }
            value.order.insert(category, at: min(max(0, index), value.order.count))
        }
    }
}

struct NotificationSettingsView: View {
    let settings: NotificationSettings

    /// Few enough to scan. A saved duration that is not listed is added.
    private static let durations: [TimeInterval] = [1, 2, 3, 4, 5, 6, 8, 10, 15, 20, 30]

    var body: some View {
        let preferences = settings.preferences
        SettingsPage {
            Text("Choose what brings Kajo into view, highest priority first. Your queue always keeps every category.")
                .foregroundStyle(.secondary)

            ReorderableRows(ids: preferences.order, title: \.title, move: settings.move) { category in
                Toggle(category.title, isOn: Binding(get: {
                    preferences.enabled.contains(category)
                }, set: { enabled in
                    settings.edit { value in
                        if enabled { value.enabled.insert(category) } else { value.enabled.remove(category) }
                    }
                }))
                Spacer()
                Picker("\(category.title) duration", selection: Binding(get: {
                    preferences.overrides[category]
                }, set: { value in settings.edit { $0.overrides[category] = value } })) {
                    Text("Default").tag(TimeInterval?.none)
                    Divider()
                    ForEach(durations(including: preferences.overrides[category]), id: \.self) {
                        Text(label($0)).tag(TimeInterval?.some($0))
                    }
                }
                .labelsHidden()
                .fixedSize()
            }

            Picker("Default duration", selection: Binding(get: { preferences.duration }, set: { value in
                settings.edit { $0.duration = value }
            })) {
                ForEach(durations(including: preferences.duration), id: \.self) { Text(label($0)).tag($0) }
            }
            .fixedSize()

            HStack {
                Text(preferences.enabled.isEmpty
                     ? "All notifications are off. Show queue and hover still work."
                     : "Hover a notification to hold it open.")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Restore defaults") { settings.edit { $0 = .defaults } }
            }
        }
    }

    private func durations(including saved: TimeInterval?) -> [TimeInterval] {
        Set(Self.durations + [saved].compactMap { $0 }).sorted()
    }

    private func label(_ duration: TimeInterval) -> String {
        duration == 1 ? "1 second" : "\(Int(duration)) seconds"
    }
}
