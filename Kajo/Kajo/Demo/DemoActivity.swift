import KajoIsland
import SwiftUI

/// Pretends to be a feature with content that stays, such as music, so the
/// island can be tried before a real one exists. Off until switched on.
@Observable
final class DemoActivity: IslandActivity {
    let id = ActivityID(rawValue: "demo")
    let expandedWidth: CGFloat = 320
    let revision = 0
    private(set) var isRunning = false

    @ObservationIgnored private weak var island: IslandController?

    func start(on island: IslandController) { self.island = island }

    func setRunning(_ running: Bool) {
        guard running != isRunning else { return }
        isRunning = running
        let now = Date.now
        island?.change(now: now) {
            $0.setExpanded(running ? ExpandedContent(size: CGSize(width: expandedWidth, height: 72), hasContent: true) : nil,
                           for: id, now: now)
            $0.setOngoing(running ? OngoingContent(startedAt: now, layout: .besideNotch(sideWidth: 48)) : nil,
                          for: id, now: now)
        }
    }

    func compactView(for content: IslandPresentation.Content) -> AnyView { AnyView(DemoCompactView()) }

    func expandedView() -> AnyView { AnyView(DemoExpandedView()) }

    func expandedViewDidChange(isOpen: Bool, now: Date) {}
}

private struct DemoCompactView: View {
    var body: some View {
        HStack {
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(.orange.gradient)
                .frame(width: 18, height: 18)
            Spacer()
            Image(systemName: "waveform")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.orange)
        }
        .padding(.horizontal, 12)
        .accessibilityElement()
        .accessibilityLabel("Demo activity")
    }
}

private struct DemoExpandedView: View {
    var body: some View {
        HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(.orange.gradient)
                .frame(width: 44, height: 44)
            VStack(alignment: .leading, spacing: 2) {
                Text("Demo activity").font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                Text("Stays until switched off").font(.system(size: 11)).foregroundStyle(.white.opacity(0.6))
            }
            Spacer()
        }
        .padding(.horizontal, 16)
        .frame(height: 72)
    }
}
