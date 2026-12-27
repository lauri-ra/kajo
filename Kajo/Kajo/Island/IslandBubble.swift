import KajoIsland
import SwiftUI

/// The bubble and the strip that joins it to the island. It follows the island's
/// size as well as its own place, since the strip depends on the space between
/// them at every step of the movement.
struct BubbleSurface<Content: View>: View, Animatable {
    var bodySize: CGSize
    var bodyShift: CGFloat

    /// Measured from the middle of the island.
    var centreX: CGFloat
    let centreY: CGFloat
    let hasHousing: Bool
    let isHovered: Bool
    let content: Content

    var animatableData: AnimatablePair<CGSize.AnimatableData, AnimatablePair<CGFloat, CGFloat>> {
        get { AnimatablePair(bodySize.animatableData, AnimatablePair(bodyShift, centreX)) }
        set {
            bodySize.animatableData = newValue.first
            bodyShift = newValue.second.first
            centreX = newValue.second.second
        }
    }

    var body: some View {
        let size = IslandLayout.bubbleSize
        // A floating island ends in a round corner. Beside a housing the end is nearly
        // straight, and a circle inside it is close enough.
        let radius = hasHousing ? size / 2 : max(0, min(IslandLayout.cardRadius, bodySize.height / 2))
        let end = CGPoint(x: bodySize.width / 2 - radius - centreX, y: hasHousing ? 0 : radius - centreY)
        BubbleShape(islandEnd: BubbleNeck.Circle(centre: end, radius: radius))
            .fill(.black)
            .overlay { content.frame(width: size, height: size).clipShape(.circle) }
            .frame(width: size, height: size)
            .scaleEffect(isHovered ? 1.1 : 1)
            .animation(IslandChrome.motion, value: isHovered)
            .offset(x: bodyShift + centreX, y: centreY - size / 2)
            // The values above are already the steps of an animation.
            .transaction { $0.animation = nil }
    }
}

/// A circle filling its frame, and while the island's end is close, the strip
/// between them. The strip is drawn outside the frame.
private struct BubbleShape: Shape {
    /// Measured from the bubble's centre.
    let islandEnd: BubbleNeck.Circle

    func path(in rect: CGRect) -> Path {
        let circle = Path(ellipseIn: rect)
        let bubble = BubbleNeck.Circle(centre: .zero, radius: rect.width / 2)
        guard let neck = BubbleNeck(from: islandEnd, to: bubble) else { return circle }

        var strip = Path()
        addArc(of: neck.above, from: islandEnd, to: bubble, on: &strip)
        addArc(of: neck.below, from: bubble, to: islandEnd, on: &strip)
        strip.closeSubpath()
        // Only adding it to the path could cut a hole where the two overlap.
        return circle.union(strip.offsetBy(dx: rect.midX, dy: rect.midY))
    }

    /// Between the points where the arc touches the two circles, on the side facing the strip.
    private func addArc(of arc: BubbleNeck.Circle, from start: BubbleNeck.Circle, to end: BubbleNeck.Circle, on path: inout Path) {
        func angle(_ circle: BubbleNeck.Circle) -> Double {
            atan2(circle.centre.y - arc.centre.y, circle.centre.x - arc.centre.x)
        }
        let sweep = (angle(end) - angle(start)).remainder(dividingBy: 2 * .pi)
        path.addRelativeArc(center: arc.centre, radius: arc.radius,
                            startAngle: .radians(angle(start)), delta: .radians(sweep))
    }
}

struct BubbleButton: View {
    let title: String
    let content: AnyView
    let select: () -> Void

    var body: some View {
        Button(action: select) {
            content
                .frame(width: IslandLayout.bubbleSize, height: IslandLayout.bubbleSize)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityHint("Shows it in the island")
    }
}
