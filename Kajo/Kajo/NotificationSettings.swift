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

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Notifications").font(.title2.bold())
            Text("Choose what brings Kajo into view. Your queue always keeps every category.")
                .foregroundStyle(.secondary)

            Stepper(value: Binding(get: { settings.preferences.duration }, set: { value in
                settings.edit { $0.duration = value }
            }), in: 1...30, step: 1) {
                Text("Default duration: \(Int(settings.preferences.duration)) seconds")
            }

            Text("Priority · Highest first").font(.headline)
            Text("Drag to reorder, or use the arrow buttons. Durations count readable time.")
                .font(.caption).foregroundStyle(.secondary)

            ForEach(settings.preferences.order, id: \.self) { category in
                categoryRow(category)
                    .padding(10)
                    .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 8))
                    .draggable(category.rawValue)
                    .dropDestination(for: String.self) { values, _ in
                        guard let raw = values.first, let moved = NotificationCategory(rawValue: raw),
                              let index = settings.preferences.order.firstIndex(of: category) else { return false }
                        settings.move(moved, to: index)
                        return true
                    }
            }

            HStack {
                Text(settings.preferences.enabled.isEmpty
                     ? "All notifications are off. Show queue and hover still work."
                     : "Hover a notification to hold it open.")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Restore defaults") { settings.edit { $0 = .defaults } }
            }
        }
        .padding(24)
        .frame(width: 570)
    }

    private func categoryRow(_ category: NotificationCategory) -> some View {
        let index = settings.preferences.order.firstIndex(of: category) ?? 0
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: "line.3.horizontal").foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
                Toggle(category.title, isOn: Binding(get: {
                    settings.preferences.enabled.contains(category)
                }, set: { enabled in
                    settings.edit { value in
                        if enabled { value.enabled.insert(category) } else { value.enabled.remove(category) }
                    }
                }))
                Spacer()
                Button { settings.move(category, to: index - 1) } label: { Image(systemName: "chevron.up") }
                    .disabled(index == 0)
                    .accessibilityLabel("Move \(category.title) up")
                Button { settings.move(category, to: index + 1) } label: { Image(systemName: "chevron.down") }
                    .disabled(index == settings.preferences.order.count - 1)
                    .accessibilityLabel("Move \(category.title) down")
            }
            HStack {
                Toggle("Custom duration", isOn: Binding(get: {
                    settings.preferences.overrides[category] != nil
                }, set: { custom in
                    settings.edit { $0.overrides[category] = custom ? $0.duration : nil }
                }))
                .accessibilityLabel("Custom duration for \(category.title)")
                Spacer()
                if let hold = settings.preferences.overrides[category] {
                    Stepper("\(Int(hold)) seconds", value: Binding(get: {
                        settings.preferences.hold(for: category)
                    }, set: { value in settings.edit { $0.overrides[category] = value } }), in: 1...30, step: 1)
                        .accessibilityLabel("\(category.title) duration")
                } else {
                    Text("Use default").foregroundStyle(.secondary)
                }
            }
            .font(.caption)
        }
    }
}
