import KajoControls
import SwiftUI

struct LevelDisplay: Equatable {
    let symbolName: String
    let level: Double
    let label: String

    /// Set when the latest press asked for more than there is.
    var limit: LevelLimit?

    /// Counts those presses, so that each one is seen though the level stays the same.
    private(set) var pushes = 0

    func pushing(after previous: Self) -> Self {
        var copy = self
        copy.pushes = previous.pushes + 1
        return copy
    }

    /// The waves of the speaker fill in with the level. Headphones and the like show
    /// their own symbol instead. Silence looks the same on all of them.
    static func volume(_ level: Double, device: String? = nil, limit: LevelLimit? = nil) -> Self {
        Self(symbolName: level == 0 ? "speaker.slash.fill" : device ?? "speaker.wave.3.fill", level: level,
             label: level == 0 ? "Muted" : "Volume \(percent(level))", limit: limit)
    }

    static func brightness(_ level: Double, limit: LevelLimit? = nil) -> Self {
        Self(symbolName: level < 0.5 ? "sun.min.fill" : "sun.max.fill", level: level,
             label: "Brightness \(percent(level))", limit: limit)
    }

    private static func percent(_ level: Double) -> String { "\(Int((level * 100).rounded())) percent" }
}

struct LevelCompactView: View {
    static let sideWidth: CGFloat = 80
    static let pillWidth: CGFloat = 190

    /// How far the bar gives way at its limit.
    private static let stretch: CGFloat = 5

    /// Longer than the pause between repeats, so a held key keeps the bar stretched
    /// instead of shaking it.
    private static let pushDuration: Duration = .milliseconds(120)

    let level: LevelDisplay

    @Environment(\.isBesideNotch) private var isBesideNotch
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pushed: LevelLimit?

    var body: some View {
        HStack(spacing: isBesideNotch ? 0 : 6) {
            // A fixed width keeps it still when the symbol changes.
            Image(systemName: level.symbolName, variableValue: level.level)
                .font(.system(size: 12, weight: .semibold))
                .frame(width: 20, alignment: .leading)
                .contentTransition(.identity)
            if isBesideNotch { Spacer() }
            Capsule().fill(.white.opacity(0.25))
                .overlay(alignment: .leading) {
                    Rectangle().fill(.white).scaleEffect(x: level.level, anchor: .leading)
                }
                .clipShape(.capsule)
                .frame(height: pushed == nil ? 5 : 4)
                .padding(pushed == .minimum ? .leading : .trailing, pushed == nil ? 0 : -Self.stretch)
                .animation(pushed == nil ? .spring(response: 0.32, dampingFraction: 0.5)
                    : .spring(response: 0.16, dampingFraction: 0.9), value: pushed)
                .frame(width: isBesideNotch ? 56 : nil, height: 5)
                .animation(.easeOut(duration: 0.12), value: level.level)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 12)
        .task(id: level.pushes) {
            // A new press cancels this and starts over, so the bar is let go after the last one.
            pushed = reduceMotion ? nil : level.limit
            try? await Task.sleep(for: Self.pushDuration)
            if !Task.isCancelled { pushed = nil }
        }
        .accessibilityElement()
        .accessibilityLabel(level.label)
    }
}
