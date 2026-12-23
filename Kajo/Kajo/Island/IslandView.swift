import KajoIsland
import SwiftUI

/// Fixed AppKit stage, animated SwiftUI body. Text is laid out at its natural
/// size and clipped during the morph, never scaled with the hosting view.
struct IslandView: View, Equatable {
    var layout: IslandLayout?
    var isExpanded = false
    var reduceMotion = false

    /// False when `compact` only holds what was last shown. Fading that out while
    /// the open view fades in would flash an old alert.
    var isCompactShown = false
    var compact = IslandSlot()
    var compactFrame: CGRect = .zero
    var expanded = IslandSlot()
    var isSwitching = false
    var switcher = IslandSwitcher()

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
                                  topInset: topInset, housingWidth: layout.housingWidth,
                                  compact: compactContent(layout, attached: attached),
                                  expanded: expandedContent(layout, attached: attached),
                                  switcher: switcherContent(layout, attached: attached))
                .animation(reduceMotion ? nil : motion, value: geometry)
        } else {
            let shape = RoundedRectangle(cornerRadius: IslandChrome.expandedRadius, style: .continuous)
            shape.fill(.black)
                .overlay(alignment: .top) {
                    ZStack(alignment: .top) {
                        compactContent(layout, attached: attached)
                        expandedContent(layout, attached: attached)
                    }
                }
                .overlay(alignment: .bottom) { switcherContent(layout, attached: attached) }
                .clipShape(shape)
                .frame(width: width, height: height)
                .animation(reduceMotion ? nil : IslandChrome.widthMotion, value: width)
                .animation(reduceMotion ? nil : IslandChrome.motion, value: height)
        }
    }

    /// Keyed by activity, so one replacing another crossfades with each keeping
    /// its own place instead of jumping to the other's.
    private func compactContent(_ layout: IslandLayout, attached: Bool) -> some View {
        ZStack(alignment: .top) {
            compact.view
                .frame(width: compactFrame.width, height: compactFrame.height)
                .padding(.top, compactFrame.minY)
                .id(compact.activity)
                .transition(.opacity)
        }
        .animation(contentFade, value: compact.activity)
        .modifier(ContentVisibility(isShown: isCompactShown, layout: layout, attached: attached, fade: contentFade))
    }

    private func expandedContent(_ layout: IslandLayout, attached: Bool) -> some View {
        ZStack(alignment: .top) {
            ScrollView {
                expanded.view
                    .frame(width: expanded.width)
            }
            .scrollIndicators(.hidden)
            .frame(width: expanded.width)
            .id(expanded.activity)
            .transition(.opacity)
        }
        // Opening one activity after another was open must not show the old one.
        .animation(isSwitching ? contentFade : nil, value: expanded.activity)
        .padding(.top, layout.topInset)
        .padding(.bottom, switcher.isShown ? IslandLayout.switcherHeight : 0)
        .modifier(ContentVisibility(isShown: isExpanded, layout: layout, attached: attached, fade: contentFade))
    }

    private func switcherContent(_ layout: IslandLayout, attached: Bool) -> some View {
        ZStack {
            if switcher.isShown { switcher.transition(.opacity) }
        }
        .animation(contentFade, value: switcher.isShown)
        // Moves the row as one piece while the island resizes around it.
        .geometryGroup()
        .modifier(ContentVisibility(isShown: isExpanded, layout: layout, attached: attached, fade: contentFade))
    }

    private var contentFade: Animation { reduceMotion ? IslandChrome.reducedMotionFade : IslandChrome.fade }
}

/// Only the silhouette in use shows content. The other one is still fading out
/// and would briefly repeat it.
private struct ContentVisibility: ViewModifier {
    let isShown: Bool
    let layout: IslandLayout
    let attached: Bool
    let fade: Animation

    func body(content: Content) -> some View {
        content
            .opacity(isShown ? 1 : 0)
            .animation(fade, value: isShown)
            .opacity(layout.isContentVisible ? 1 : 0)
            .animation(fade, value: layout.isContentVisible)
            .opacity(attached == layout.isEdgeAttached ? 1 : 0)
            // Hidden content lies over the visible one and must not take its clicks.
            .allowsHitTesting(isShown && attached == layout.isEdgeAttached)
    }
}

/// Interpolate the attached surface as one geometry. Recompute its path and
/// clip at each intermediate size instead of letting separate frame and shape
/// animations stretch the lip toward the final layout.
private struct AttachedIslandSurface<Compact: View, Expanded: View, Switcher: View>: View, Animatable {
    var bodyWidth: CGFloat
    var bodyHeight: CGFloat
    var notchAmount: CGFloat
    let topInset: CGFloat
    let housingWidth: CGFloat
    let compact: Compact
    let expanded: Expanded
    let switcher: Switcher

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
        let shape = IslandShape(shoulder: IslandChrome.shoulder, topInset: topInset, housingWidth: housingWidth,
                                notchAmount: blend)
        // The lip has no content. Reveal the open view partway through its growth,
        // using the same progress so interruption cannot leave a delayed fade.
        let expandedOpacity = topInset > 0 ? 1 : min(1, max(0, (blend - 0.8) / 0.2))

        shape.fill(.black)
            .overlay(alignment: .top) {
                ZStack(alignment: .top) {
                    compact
                    expanded.opacity(expandedOpacity)
                }
            }
            .overlay(alignment: .bottom) { switcher.opacity(expandedOpacity) }
            .clipShape(shape)
            .frame(width: max(0, bodyWidth) + 2 * IslandChrome.shoulder * blend,
                   height: topInset + max(0, bodyHeight))
            // This view already supplies the interpolated geometry. Its frame
            // and clip must use it directly, without starting more animations.
            .transaction { $0.animation = nil }
    }
}
