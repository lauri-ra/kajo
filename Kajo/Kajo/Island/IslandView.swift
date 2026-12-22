import KajoIsland
import SwiftUI

/// Fixed AppKit stage, animated SwiftUI body. Text is laid out at its natural
/// size and clipped during the morph, never scaled with the hosting view.
struct IslandView: View, Equatable {
    var layout: IslandLayout?
    var isExpanded = false
    var reduceMotion = false
    var compact = IslandSlot()
    var expanded = IslandSlot()

    var body: some View {
        // Keep each silhouette's hidden pose alive: the recovery lip grows
        // from zero at the edge, while notifications descend from above it.
        if let layout {
            ZStack(alignment: .top) {
                bodySurface(layout, attached: true)
                bodySurface(layout, attached: false)
            }
        }
    }

    private func bodySurface(_ layout: IslandLayout, attached: Bool) -> some View {
        let active = attached == layout.isEdgeAttached
        let width = active ? layout.bodySize.width : (attached ? ScreenMetrics.housinglessIslandWidth : 36)
        let height = active ? layout.bodySize.height : (attached ? 0 : 36)
        let inset = active ? layout.topInset : 0
        let y = active ? layout.offset : (attached ? 0 : -56)
        let shown = active && layout.isVisible
        let notchAmount: CGFloat = inset > 0 || isExpanded ? 1 : 0

        return surface(layout, attached: attached, width: width, height: height,
                       topInset: inset, notchAmount: notchAmount)
            .shadow(color: .black.opacity(0.35), radius: 10, x: 0, y: 4)
            .opacity(shown ? 1 : 0)
            .offset(y: y)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .animation(reduceMotion ? nil : IslandChrome.travel, value: y)
            .animation(reduceMotion ? IslandChrome.reducedMotionFade : IslandChrome.surfaceFade, value: shown)
            .allowsHitTesting(shown)
            .accessibilityHidden(!shown)
    }

    @ViewBuilder private func surface(_ layout: IslandLayout, attached: Bool, width: CGFloat, height: CGFloat,
                                      topInset: CGFloat, notchAmount: CGFloat) -> some View {
        if attached {
            let geometry = AnimatablePair(AnimatablePair(width, height), notchAmount)
            let motion = topInset == 0 && isExpanded ? IslandChrome.expansion : IslandChrome.motion
            AttachedIslandSurface(bodyWidth: width, bodyHeight: height, notchAmount: notchAmount,
                                  topInset: topInset, content: presentations(layout))
                .animation(reduceMotion ? nil : motion, value: geometry)
        } else {
            let shape = RoundedRectangle(cornerRadius: isExpanded ? 18 : 36, style: .continuous)
            shape.fill(.black).overlay { presentations(layout) }.clipShape(shape)
                .frame(width: width, height: height)
                .animation(reduceMotion ? nil : IslandChrome.widthMotion, value: width)
                .animation(reduceMotion ? nil : IslandChrome.motion, value: height)
        }
    }

    private func presentations(_ layout: IslandLayout) -> some View {
        ZStack(alignment: .top) {
            compact.view
                .frame(width: layout.compactFrame.width, height: layout.compactFrame.height)
                .opacity(isExpanded ? 0 : 1)
            ScrollView {
                expanded.view
                    .frame(width: expanded.width)
            }
            .scrollIndicators(.hidden)
            .frame(width: expanded.width)
            .opacity(isExpanded ? 1 : 0)
        }
        .padding(.top, layout.topInset)
        .opacity(layout.isContentVisible ? 1 : 0)
        .animation(reduceMotion ? IslandChrome.reducedMotionFade : IslandChrome.fade, value: layout.isContentVisible)
        .animation(reduceMotion ? IslandChrome.reducedMotionFade : IslandChrome.fade, value: isExpanded)
    }
}

/// Interpolate the attached surface as one geometry. Recompute its path and
/// clip at each intermediate size instead of letting separate frame and shape
/// animations stretch the lip toward the final layout.
private struct AttachedIslandSurface<Content: View>: View, Animatable {
    var bodyWidth: CGFloat
    var bodyHeight: CGFloat
    var notchAmount: CGFloat
    let topInset: CGFloat
    let content: Content

    var animatableData: AnimatablePair<AnimatablePair<CGFloat, CGFloat>, CGFloat> {
        get { AnimatablePair(AnimatablePair(bodyWidth, bodyHeight), notchAmount) }
        set {
            bodyWidth = newValue.first.first
            bodyHeight = newValue.first.second
            notchAmount = newValue.second
        }
    }

    var body: some View {
        let blend = min(1, max(0, notchAmount))
        let shape = IslandShape(shoulder: IslandChrome.shoulder, topInset: topInset, notchAmount: blend)
        // The lip has no content. Reveal the queue partway through its growth,
        // using the same progress so interruption cannot leave a delayed fade.
        let contentOpacity = topInset > 0 ? 1 : min(1, max(0, (blend - 0.8) / 0.2))

        shape.fill(.black)
            .overlay(alignment: .top) { content.opacity(contentOpacity) }
            .clipShape(shape)
            .frame(width: max(0, bodyWidth) + 2 * IslandChrome.shoulder * blend,
                   height: topInset + max(0, bodyHeight))
            // This view already supplies the interpolated geometry. Its frame
            // and clip must use it directly, without starting more animations.
            .transaction { $0.animation = nil }
    }
}
