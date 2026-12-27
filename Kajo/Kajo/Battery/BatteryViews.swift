import KajoBattery
import SwiftUI

struct BatteryDisplay: Equatable {
    var event: BatteryEvent
    var percent: Int
    var isCharging: Bool

    var title: String {
        switch event {
        case .low: "Low Battery"
        case .unplugged: "On Battery"
        case .pluggedIn: isCharging ? "Charging" : (percent >= 100 ? "Charged" : "Plugged In")
        }
    }

    var color: Color {
        switch event {
        case .low: .red
        case .unplugged: .white
        case .pluggedIn: .green
        }
    }
}

struct BatteryCompactView: View {
    /// The longest title has to fit beside the notch, not run under it.
    static let sideWidth: CGFloat = 80
    static let pillWidth: CGFloat = 180

    let battery: BatteryDisplay

    var body: some View {
        HStack(spacing: 5) {
            Text(battery.title).foregroundStyle(battery.event == .low ? battery.color : .white)
            Spacer()
            Text("\(battery.percent)%").monospacedDigit().foregroundStyle(battery.color)
            BatteryIcon(level: Double(battery.percent) / 100, color: battery.color)
        }
        .font(.system(size: 11, weight: .semibold))
        .lineLimit(1)
        .padding(.horizontal, 12)
        .accessibilityElement()
        .accessibilityLabel("\(battery.title), \(battery.percent) percent")
    }
}

/// Drawn by hand, because the system symbols only come in quarter steps.
private struct BatteryIcon: View {
    let level: Double
    let color: Color

    var body: some View {
        HStack(spacing: 1) {
            RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                .fill(color.opacity(0.35))
                .overlay(alignment: .leading) {
                    Rectangle().fill(color).frame(width: 22 * min(max(level, 0.08), 1))
                }
                .clipShape(.rect(cornerRadius: 3.5, style: .continuous))
                .frame(width: 22, height: 11)
            Capsule().fill(color.opacity(level >= 1 ? 1 : 0.35)).frame(width: 1.5, height: 4)
        }
    }
}
