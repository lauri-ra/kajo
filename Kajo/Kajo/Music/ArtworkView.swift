import SwiftUI

/// The cover, which turns over like a card to show the next one on its back.
struct ArtworkView: View {
    let isGoingBack: Bool
    let size: CGFloat
    let radius: CGFloat
    private let image: CGImage?

    /// What is on the card, which can be a moment behind `image`.
    @State private var front: CGImage?
    @State private var back: CGImage?

    /// Counted up or down, so that the card always turns onwards from where it is.
    @State private var turns = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(image: CGImage?, isGoingBack: Bool, size: CGFloat, radius: CGFloat) {
        self.image = image
        self.isGoingBack = isGoingBack
        self.size = size
        self.radius = radius
        _front = State(initialValue: image)
    }

    var body: some View {
        Group {
            if reduceMotion {
                ZStack { face(front).id(front.map { ObjectIdentifier($0) }).transition(EvenFade()) }
                    .compositingGroup()
                    .animation(.easeInOut(duration: 0.35), value: turns)
                    .clipShape(shape)
            } else {
                TurningCard(position: Double(turns), target: Double(turns), blur: size * 0.09, shape: shape,
                            front: face(front), back: face(back))
                    // The card shapes the movement itself.
                    .animation(.linear(duration: CardTurn.duration), value: turns)
            }
        }
        .frame(width: size, height: size)
        .task(id: image.map { ObjectIdentifier($0) }) {
            // A new cover often arrives a moment after its track. Until then the old
            // one stays, so that the empty one does not show in between.
            if image == nil { try? await Task.sleep(for: .seconds(1.5)) }
            guard !Task.isCancelled, image !== front else { return }
            back = front
            front = image
            turns += isGoingBack ? -1 : 1
        }
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: radius, style: .continuous) }

    private func face(_ image: CGImage?) -> some View {
        ZStack {
            if let image {
                Image(decorative: image, scale: 1).resizable().scaledToFill()
            } else {
                Rectangle().fill(Color(white: 0.15))
                Image(systemName: "music.note").font(.system(size: size * 0.45)).foregroundStyle(.white.opacity(0.6))
            }
        }
        .frame(width: size, height: size)
    }
}

/// One moment of a turn. The timing is measured from the iPhone, frame by frame.
private struct CardTurn {
    /// Until the new cover is sharp. The card itself has settled halfway through.
    static let duration = 0.75

    let degrees: Double
    let showsFront: Bool

    /// How far out of focus the visible side is, from 0 to 1.
    let softness: Double
    let paleness: Double

    /// - Parameters:
    ///   - position: Moves evenly towards `target`, by one for each turn. A second skip
    ///     during a turn leaves more than one to go.
    init(position: Double, target: Double) {
        let left = abs(target - position)
        let later = max(0, left.rounded(.up) - 1)
        let progress = 1 - (left - later)
        let turned = 180 * Self.spring(progress) / Self.spring(1)
        let isPastEdge = turned > 90
        // Never past a quarter turn, where a side would be mirrored.
        degrees = (target < position ? 1 : -1) * (isPastEdge ? turned - 180 : turned)
        showsFront = isPastEdge && later == 0
        let unfocused = 1 - progress * progress * (3 - 2 * progress)
        softness = showsFront ? unfocused : later == 0 ? min(progress * 8, 0.4) : 0
        paleness = showsFront ? unfocused : 0
    }

    private static func spring(_ progress: Double) -> Double {
        Spring(response: 0.58, dampingRatio: 0.9).value(target: 1, time: progress * duration)
    }
}

private struct TurningCard<Face: View>: View, Animatable {
    var position: Double
    let target: Double
    let blur: CGFloat
    let shape: RoundedRectangle
    let front: Face
    let back: Face

    var animatableData: Double {
        get { position }
        set { position = newValue }
    }

    var body: some View {
        let turn = CardTurn(position: position, target: target)
        let radius = blur * turn.softness
        ZStack {
            back.opacity(turn.showsFront ? 0 : 1)
            front.opacity(turn.showsFront || position == target ? 1 : 0)
        }
        // A blur too small to see still moves the edges by a pixel.
        .blur(radius: radius < 0.6 ? 0 : radius, opaque: true)
        .overlay(.white.opacity(0.2 * turn.paleness))
        .clipShape(shape)
        .rotation3DEffect(.degrees(turn.degrees), axis: (x: 0, y: 1, z: 0), perspective: 0.05)
        // These are already the steps of an animation.
        .transaction { $0.animation = nil }
    }
}

/// Adds the two pictures' light together. Two plain fades let the black behind them
/// through halfway, which looks like a blink.
private struct EvenFade: Transition {
    func body(content: Content, phase: TransitionPhase) -> some View {
        content
            .opacity(phase.isIdentity ? 1 : 0)
            .blendMode(.plusLighter)
    }
}
