import KajoIsland
import SwiftUI

/// Fixed numbers for the island's chrome.
enum IslandChrome {

    static let shoulder = IslandLayout.shoulder
    static let expandedRadius = IslandShape.maxBottomRadius
    static let durationScale = IslandMotion.durationScale

    static let motion: Animation = .spring(response: 0.34 * durationScale, dampingFraction: 0.82)
    /// Close enough behind the fingers to feel attached, but without passing on their jitter.
    static let following: Animation = .interactiveSpring(response: 0.08, dampingFraction: 1)

    /// How long until `motion` has visibly stopped.
    static let settling: Duration = .milliseconds(700)
    static let travel: Animation = .easeInOut(duration: 0.18 * durationScale)
    static let surfaceFade: Animation = .easeInOut(duration: 0.1 * durationScale)
    static let reducedMotionFade: Animation = .easeInOut(duration: 0.16)

    /// Faster than the growth, so the wording settles before the shape stops.
    static let fade: Animation = .easeInOut(duration: 0.16 * durationScale)

    /// Slower than the fade, so content is still coming into focus once it can be seen.
    static let focus: Animation = .easeOut(duration: 0.32 * durationScale)
    static let blurRadius: CGFloat = 8
}

/// The island's silhouette around a camera housing: rounded bottom corners, and
/// shoulders that flare out where it meets the edge of the screen.
///
/// `UnevenRoundedRectangle` cannot do the shoulders — every corner it offers
/// curves the other way.
struct IslandShape: Shape {

    let shoulder: CGFloat

    /// The housing band at the top, which has no pixels behind it.
    let topInset: CGFloat

    /// The housing's own width. Content only beside it reaches no lower than the
    /// housing does, so the corners round by how far the sides stick out.
    var housingWidth: CGFloat = 0

    static let maxBottomRadius = IslandLayout.cardRadius
    static let maxSideRadius: CGFloat = 10

    func path(in rect: CGRect) -> Path {
        let flare = max(0, min(shoulder, rect.width / 2, rect.height / 2))
        let visible = max(0, rect.height - topInset)

        // Derived from the rect rather than passed in, so it rounds off as the
        // island grows with no interpolation to set up.
        let width = max(0, rect.width - 2 * flare)
        let side = topInset > 0 ? max(0, (width - housingWidth) / 2) : 0
        let radius = min(Self.maxBottomRadius, max(visible / 2, min(side, Self.maxSideRadius)), width / 2)

        let left = rect.minX + flare
        let right = rect.maxX - flare
        let arcControl: CGFloat = 0.5522847498

        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))

        path.addCurve(
            to: CGPoint(x: left, y: rect.minY + flare),
            control1: CGPoint(x: rect.minX + arcControl * flare, y: rect.minY),
            control2: CGPoint(x: left, y: rect.minY + flare * (1 - arcControl))
        )

        path.addLine(to: CGPoint(x: left, y: rect.maxY - radius))
        path.addRelativeArc(
            center: CGPoint(x: left + radius, y: rect.maxY - radius),
            radius: radius,
            startAngle: .degrees(180),
            delta: .degrees(-90)
        )

        path.addLine(to: CGPoint(x: right - radius, y: rect.maxY))
        path.addRelativeArc(
            center: CGPoint(x: right - radius, y: rect.maxY - radius),
            radius: radius,
            startAngle: .degrees(90),
            delta: .degrees(-90)
        )

        path.addLine(to: CGPoint(x: right, y: rect.minY + flare))
        path.addCurve(
            to: CGPoint(x: rect.maxX, y: rect.minY),
            control1: CGPoint(x: right, y: rect.minY + flare * (1 - arcControl)),
            control2: CGPoint(x: rect.maxX - arcControl * flare, y: rect.minY)
        )

        path.closeSubpath()

        return path
    }
}

#Preview {
    VStack(spacing: 0) {
        IslandShape(shoulder: 11, topInset: 0)
            .fill(Color.black)
            .frame(width: 207, height: 44)

        Spacer()
    }
    .frame(width: 400, height: 140)
    .background(Color.gray)
}
