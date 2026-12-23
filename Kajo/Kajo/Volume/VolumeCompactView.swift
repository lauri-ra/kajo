import KajoVolume
import SwiftUI

struct VolumeCompactView: View {
    static let sideWidth: CGFloat = 80

    let volume: VolumeLevel

    var body: some View {
        HStack(spacing: 0) {
            // Fills in its waves with the level and keeps its width.
            Image(systemName: isSilent ? "speaker.slash.fill" : "speaker.wave.3.fill", variableValue: volume.audible)
                .font(.system(size: 12, weight: .semibold))
                .frame(width: 20, alignment: .leading)
                .contentTransition(.identity)
            Spacer()
            Capsule().fill(.white.opacity(0.25))
                .overlay(alignment: .leading) {
                    Rectangle().fill(.white).frame(width: Self.barWidth * volume.audible)
                }
                .clipShape(.capsule)
                .frame(width: Self.barWidth, height: 5)
                .animation(.easeOut(duration: 0.12), value: volume.audible)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 12)
        .accessibilityElement()
        .accessibilityLabel(isSilent ? "Muted" : "Volume \(Int((volume.audible * 100).rounded())) percent")
    }

    private static let barWidth: CGFloat = 56
    private var isSilent: Bool { volume.audible == 0 }
}
