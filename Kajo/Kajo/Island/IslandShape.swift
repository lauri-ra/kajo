import KajoKit
import SwiftUI

/// Fixed numbers for the island's chrome.
enum IslandChrome {

    /// How far the shape flares past its body where it meets the screen's edge.
    static let shoulder: CGFloat = 11

    /// Transparent room for the shadow to blur into. The hosting view clips its
    /// content, so without this the blur stops dead at the island's edge.
    static let shadowMargin: CGFloat = 20

    static let durationScale = TransientPresentation.motionDurationScale
    static let widenDelay = 0.12 * durationScale
    static let retreatTravelDelay = 0.14 * durationScale
    static let contentRevealDelay = 0.18 * durationScale

    static let motion: Animation = .spring(response: 0.34 * durationScale, dampingFraction: 0.82)
    static let widthMotion: Animation = .spring(response: 0.22 * durationScale, dampingFraction: 1)
    static let travel: Animation = .easeInOut(duration: 0.18 * durationScale)
    static let surfaceFade: Animation = .easeInOut(duration: 0.1 * durationScale)
    static let reducedMotionFade: Animation = .easeInOut(duration: 0.16)

    /// Faster than the growth, so the wording settles before the shape stops.
    static let fade: Animation = .easeInOut(duration: 0.16 * durationScale)
}

/// The island's silhouette: square across the top, flared outwards at each
/// shoulder so it grows out of the camera housing rather than butting against
/// it, rounded along the bottom.
///
/// `UnevenRoundedRectangle` cannot do the shoulders — every corner it offers
/// curves the other way.
struct IslandShape: Shape {

    let shoulder: CGFloat

    /// The housing band at the top, which has no pixels behind it.
    let topInset: CGFloat

    static let maxBottomRadius: CGFloat = 22

    func path(in rect: CGRect) -> Path {
        let flare = max(0, min(shoulder, rect.width / 2))
        let visible = max(0, rect.height - topInset)

        // Derived from the rect rather than passed in, so it rounds off as the
        // island grows with no interpolation to set up.
        let radius = min(Self.maxBottomRadius, visible / 2, (rect.width - 2 * flare) / 2)

        let left = rect.minX + flare
        let right = rect.maxX - flare

        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))

        // Centring the arc on the outer edge puts the black outside the circle,
        // which is what makes the shoulder concave.
        path.addRelativeArc(
            center: CGPoint(x: rect.minX, y: rect.minY + flare),
            radius: flare,
            startAngle: .degrees(-90),
            delta: .degrees(90)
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
        path.addRelativeArc(
            center: CGPoint(x: rect.maxX, y: rect.minY + flare),
            radius: flare,
            startAngle: .degrees(180),
            delta: .degrees(90)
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
