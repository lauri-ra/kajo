import SwiftUI

struct LevelDisplay: Equatable {
    let symbolName: String
    let level: Double
    let label: String

    /// The waves of the speaker fill in with the level. Silence gets its own symbol.
    static func volume(_ level: Double) -> Self {
        Self(symbolName: level == 0 ? "speaker.slash.fill" : "speaker.wave.3.fill", level: level,
             label: level == 0 ? "Muted" : "Volume \(percent(level))")
    }

    static func brightness(_ level: Double) -> Self {
        Self(symbolName: level < 0.5 ? "sun.min.fill" : "sun.max.fill", level: level,
             label: "Brightness \(percent(level))")
    }

    private static func percent(_ level: Double) -> String { "\(Int((level * 100).rounded())) percent" }
}

struct LevelCompactView: View {
    static let sideWidth: CGFloat = 80
    static let pillWidth: CGFloat = 190

    let level: LevelDisplay

    @Environment(\.isBesideNotch) private var isBesideNotch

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
                .frame(width: isBesideNotch ? 56 : nil, height: 5)
                .animation(.easeOut(duration: 0.12), value: level.level)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 12)
        .accessibilityElement()
        .accessibilityLabel(level.label)
    }
}
