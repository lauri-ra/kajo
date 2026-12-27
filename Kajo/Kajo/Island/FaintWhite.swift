import SwiftUI

/// White at less than full strength, for what matters less on the black island. It
/// gets stronger when the user has asked macOS to increase contrast.
nonisolated struct FaintWhite: ShapeStyle {
    let opacity: Double
    let increasedOpacity: Double

    func resolve(in environment: EnvironmentValues) -> Color { color(isIncreased: environment.increasesContrast) }

    /// For a colour that changes with an animation, which needs a plain one.
    func color(isIncreased: Bool) -> Color { .white.opacity(value(isIncreased: isIncreased)) }

    func value(isIncreased: Bool) -> Double { isIncreased ? increasedOpacity : opacity }
}

nonisolated extension ShapeStyle where Self == FaintWhite {
    /// For text and symbols. The fainter of two stays the fainter one.
    static func faint(_ opacity: Double) -> FaintWhite {
        FaintWhite(opacity: opacity, increasedOpacity: 1 - (1 - opacity) * 0.4)
    }

    /// For an area behind something white, which must still stand out from it.
    static func track(_ opacity: Double) -> FaintWhite {
        FaintWhite(opacity: opacity, increasedOpacity: 0.4)
    }
}

nonisolated extension EnvironmentValues {
    /// Set by the island, since a window that never becomes active may not follow the setting.
    @Entry var increasesContrast = false
}
