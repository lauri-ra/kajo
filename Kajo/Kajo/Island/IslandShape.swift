import KajoIsland
import SwiftUI

/// Fixed numbers for the island's chrome.
enum IslandChrome {

    static let shoulder = IslandLayout.shoulder
    static let expandedRadius = IslandShape.maxBottomRadius
    static let durationScale = IslandMotion.durationScale

    static let motion: Animation = .spring(response: 0.34 * durationScale, dampingFraction: 0.82)
    static let widthMotion: Animation = .spring(response: 0.22 * durationScale, dampingFraction: 1)
    static let expansion: Animation = .easeInOut(duration: 0.3 * durationScale)
    static let travel: Animation = .easeInOut(duration: 0.18 * durationScale)
    static let surfaceFade: Animation = .easeInOut(duration: 0.1 * durationScale)
    static let reducedMotionFade: Animation = .easeInOut(duration: 0.16)

    /// Faster than the growth, so the wording settles before the shape stops.
    static let fade: Animation = .easeInOut(duration: 0.16 * durationScale)
}

/// The island's silhouette: a lip with straight sides and rounded bottom
/// corners that grows flared shoulders when it expands. Physical notches
/// always keep their flared silhouette.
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

    /// Zero gives the lip square top corners; one restores the notch shoulders.
    var notchAmount: CGFloat = 1

    var animatableData: CGFloat {
        get { notchAmount }
        set { notchAmount = newValue }
    }

    static let maxBottomRadius: CGFloat = 28
    static let maxSideRadius: CGFloat = 10

    func path(in rect: CGRect) -> Path {
        // Shallow recovery lips need smaller shoulders so their top and bottom
        // curves meet without crossing. Full-size notch geometry is unchanged.
        let blend = min(1, max(0, notchAmount))
        let flare = max(0, min(shoulder, rect.width / 2, rect.height / 2)) * blend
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

        // Interpolate the top corners from square joins to concave shoulders
        // in the same path, so expanding the lip does not swap silhouettes.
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
