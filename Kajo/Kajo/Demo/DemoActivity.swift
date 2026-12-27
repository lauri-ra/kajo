import KajoIsland
import SwiftUI

/// Pretends to be a feature with content that stays, such as music, so the
/// island can be tried before a real one exists. Off until switched on.
@Observable
final class DemoActivity: IslandActivity {
    let id = ActivityID(rawValue: "demo")
    let title = "Demo"
    let symbolName = "waveform"
    let expandedWidth: CGFloat = 320
    private(set) var revision = 0
    private(set) var isRunning = false
    private var isPaused = false { didSet { revision += 1 } }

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

    func compactView(for content: IslandPresentation.Content) -> AnyView { AnyView(DemoCompactView(isPaused: isPaused)) }

    func bubbleView() -> AnyView {
        AnyView(Image(systemName: isPaused ? "pause.fill" : "waveform")
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(.orange))
    }

    func expandedView() -> AnyView { AnyView(DemoExpandedView(isPaused: isPaused) { [weak self] in
            guard let self else { return }
            isPaused.toggle()
            island?.redraw()
        }) }

    func expandedViewDidChange(isOpen: Bool, now: Date) {}
}

private struct DemoCompactView: View {
    let isPaused: Bool

    var body: some View {
        HStack {
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(.orange.gradient)
                .frame(width: 18, height: 18)
            Spacer()
            Image(systemName: isPaused ? "pause.fill" : "waveform")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.orange)
                .modifier(YieldsToBubble())
        }
        .padding(.horizontal, 12)
        .accessibilityElement()
        .accessibilityLabel("Demo activity")
    }
}

private struct DemoExpandedView: View {
    let isPaused: Bool
    let toggle: () -> Void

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
            Button(action: toggle) {
                Image(systemName: isPaused ? "play.fill" : "pause.fill")
                    .font(.system(size: 18))
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 36)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isPaused ? "Play" : "Pause")
        }
        .padding(.horizontal, 16)
        .frame(height: 72)
    }
}
