import SwiftUI

/// Previous, play/pause, and next, shaped and animated like the iPhone's.
struct PlaybackControls: View {
    enum Action { case previous, playPause, next }

    /// The highlight behind a pressed button, which is also what can be clicked.
    static let circle: CGFloat = 46

    let isPlaying: Bool
    let press: (Action) -> Void

    @State private var backwardPresses = 0
    @State private var forwardPresses = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 11) {
            button("Previous", .previous) {
                skipArrows(presses: backwardPresses).scaleEffect(x: -1)
            }
            button(isPlaying ? "Pause" : "Play", .playPause) {
                PlayPauseIcon(isPlaying: isPlaying, reduceMotion: reduceMotion)
            }
            button("Next", .next) {
                skipArrows(presses: forwardPresses)
            }
        }
        .foregroundStyle(.white)
    }

    /// Animated here rather than with `withAnimation`, which the island's edge
    /// shape cancels for everything inside it.
    private func skipArrows(presses: Int) -> some View {
        SkipArrows(progress: Double(presses))
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.35), value: presses)
    }

    private func button(_ label: String, _ action: Action, @ViewBuilder icon: () -> some View) -> some View {
        Button {
            switch action {
            case .previous: backwardPresses += 1
            case .next: forwardPresses += 1
            case .playPause: break
            }
            press(action)
        } label: {
            icon()
        }
        .buttonStyle(CircleHighlightStyle())
        .accessibilityLabel(label)
    }
}

/// A light circle that appears at once and fades slowly, so that even a quick
/// click is seen.
private struct CircleHighlightStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        let isPressed = configuration.isPressed
        configuration.label
            .frame(width: PlaybackControls.circle, height: PlaybackControls.circle)
            .background {
                Circle().fill(.white.opacity(isPressed ? 0.14 : 0))
                    .animation(isPressed ? .easeOut(duration: 0.05) : .easeOut(duration: 0.45), value: isPressed)
            }
            .contentShape(.circle)
    }
}

/// One icon shrinks away, then the other grows slightly past its size and
/// settles.
private struct PlayPauseIcon: View {
    let isPlaying: Bool
    let reduceMotion: Bool

    var body: some View {
        ZStack {
            HStack(spacing: 4) {
                ForEach(0..<2, id: \.self) { _ in
                    RoundedRectangle(cornerRadius: 2, style: .continuous).frame(width: 8, height: 26)
                }
            }
            .modifier(Swap(isShown: isPlaying, reduceMotion: reduceMotion))
            Arrowhead(radius: 2.5).frame(width: 22, height: 26)
                // A triangle looks off-centre when its box is centred.
                .offset(x: 1.5)
                .modifier(Swap(isShown: !isPlaying, reduceMotion: reduceMotion))
        }
    }

    private struct Swap: ViewModifier {
        let isShown: Bool
        let reduceMotion: Bool

        func body(content: Content) -> some View {
            content
                .scaleEffect(isShown || reduceMotion ? 1 : 0.2)
                .opacity(isShown ? 1 : 0)
                .animation(isShown ? .spring(response: 0.32, dampingFraction: 0.55).delay(0.1)
                                   : .easeIn(duration: 0.13), value: isShown)
        }
    }
}

/// Two arrows pointing right. With each press the front one shrinks away, the
/// one behind pushes into its place, and a new one grows in at the back. Whole
/// numbers of `progress` all look the same, so presses can simply add up.
private struct SkipArrows: View, Animatable {
    var progress: Double

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    private static let size = CGSize(width: 14, height: 16.5)

    var body: some View {
        let step = progress - progress.rounded(.down)
        let half = Self.size.width / 2
        ZStack {
            arrow(at: half + half * step, scale: 1 - step)
            arrow(at: -half + Self.size.width * step, scale: 1)
            arrow(at: -half - half * (1 - step), scale: step)
        }
    }

    private func arrow(at x: CGFloat, scale: CGFloat) -> some View {
        Arrowhead(radius: 1.6)
            .frame(width: Self.size.width, height: Self.size.height)
            .scaleEffect(scale)
            .opacity(scale)
            .offset(x: x)
    }
}

/// A triangle pointing right with rounded corners.
private struct Arrowhead: Shape {
    let radius: CGFloat

    func path(in rect: CGRect) -> Path {
        let top = CGPoint(x: rect.minX, y: rect.minY)
        let tip = CGPoint(x: rect.maxX, y: rect.midY)
        let bottom = CGPoint(x: rect.minX, y: rect.maxY)
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.midY))
        path.addArc(tangent1End: top, tangent2End: tip, radius: radius)
        path.addArc(tangent1End: tip, tangent2End: bottom, radius: radius)
        path.addArc(tangent1End: bottom, tangent2End: top, radius: radius)
        path.closeSubpath()
        return path
    }
}
