import KajoHeadphones
import SwiftUI

struct HeadphoneDisplay: Equatable {
    let symbolName: String
    let name: String
    let charge: Int?
}

/// Like the iPhone's when AirPods connect: the headphones on the left and a ring
/// with their charge on the right.
struct HeadphoneCompactView: View {
    static let sideWidth: CGFloat = 80
    static let pillWidth: CGFloat = 140

    let headphones: HeadphoneDisplay

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: headphones.symbolName).font(.system(size: 14, weight: .medium))
            Spacer()
            if let charge = headphones.charge {
                let color: Color = HeadphoneWatch.isLow(charge) ? .red : .green
                Text("\(charge)%").monospacedDigit().foregroundStyle(color)
                ChargeRing(level: Double(charge) / 100, color: color)
            } else {
                Text("Connected")
            }
        }
        .font(.system(size: 11, weight: .semibold))
        .foregroundStyle(.white)
        .lineLimit(1)
        .padding(.horizontal, 12)
        .accessibilityElement()
        .accessibilityLabel(headphones.charge.map { "\(headphones.name), \($0) percent" } ?? "\(headphones.name) connected")
    }
}

private struct ChargeRing: View {
    let level: Double
    let color: Color

    var body: some View {
        Circle().stroke(color.opacity(0.3), lineWidth: 2.5)
            .overlay {
                Circle().trim(from: 0, to: min(max(level, 0.03), 1))
                    .stroke(color, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            .frame(width: 13, height: 13)
            .padding(1.25)
    }
}
