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
        if let layout {
            surface(layout)
                // Closed, it should pass for part of the screen's edge, which casts none.
                .animation(reduceMotion ? IslandChrome.reducedMotionFade : IslandChrome.surfaceFade) {
                    $0.shadow(color: .black.opacity(isExpanded ? 0.35 : 0), radius: 10, x: 0, y: 4)
                }
                .opacity(layout.isVisible ? 1 : 0)
                .offset(y: layout.offset)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .animation(reduceMotion ? nil : IslandChrome.travel, value: layout.offset)
                .animation(reduceMotion ? IslandChrome.reducedMotionFade : IslandChrome.surfaceFade, value: layout.isVisible)
                .allowsHitTesting(layout.isVisible)
                .accessibilityHidden(!layout.isVisible)
        }
    }

    @ViewBuilder private func surface(_ layout: IslandLayout) -> some View {
        let size = layout.bodySize
        if layout.hasHousing {
            NotchedSurface(bodyWidth: size.width, bodyHeight: size.height,
                           topInset: layout.topInset, housingWidth: layout.housingWidth,
                           content: content(layout), switcher: switcherContent(layout))
                .animation(reduceMotion ? nil : IslandChrome.motion, value: size)
        } else {
            // The radius is limited to half the height, so a low pill has round
            // ends and becomes a card as it grows.
            let shape = RoundedRectangle(cornerRadius: IslandChrome.expandedRadius, style: .continuous)
            shape.fill(.black)
                .overlay(alignment: .top) { content(layout) }
                .overlay(alignment: .bottom) { switcherContent(layout) }
                .clipShape(shape)
                .frame(width: size.width, height: size.height)
                .animation(reduceMotion ? nil : IslandChrome.motion, value: size)
        }
    }

    private func content(_ layout: IslandLayout) -> some View {
        ZStack(alignment: .top) {
            compactContent(layout)
            expandedContent(layout)
        }
    }

    /// Keyed by activity, so one replacing another crossfades with each keeping
    /// its own place instead of jumping to the other's.
    private func compactContent(_ layout: IslandLayout) -> some View {
        ZStack(alignment: .top) {
            compact.view
                .frame(width: compactFrame.width, height: compactFrame.height)
                .padding(.top, compactFrame.minY)
                .id(compact.activity)
                .transition(BlurFade(radius: blurRadius))
        }
        .environment(\.isBesideNotch, layout.hasHousing)
        .animation(contentFade, value: compact.activity)
        .modifier(ContentVisibility(isShown: isCompactShown, layout: layout, fade: contentFade,
                                    blurRadius: blurRadius))
    }

    private func expandedContent(_ layout: IslandLayout) -> some View {
        ZStack(alignment: .top) {
            ScrollView {
                expanded.view
                    .frame(width: expanded.width)
            }
            .scrollIndicators(.hidden)
            .frame(width: expanded.width)
            .id(expanded.activity)
            .transition(BlurFade(radius: blurRadius))
        }
        // Opening one activity after another was open must not show the old one.
        .animation(isSwitching ? contentFade : nil, value: expanded.activity)
        .padding(.top, layout.topInset)
        .padding(.bottom, switcher.isShown ? IslandLayout.switcherHeight : 0)
        .modifier(ContentVisibility(isShown: isExpanded, layout: layout, fade: contentFade,
                                    blurRadius: blurRadius))
    }

    private func switcherContent(_ layout: IslandLayout) -> some View {
        ZStack {
            if switcher.isShown { switcher.transition(BlurFade(radius: blurRadius)) }
        }
        .animation(contentFade, value: switcher.isShown)
        // Moves the row as one piece while the island resizes around it.
        .geometryGroup()
        .modifier(ContentVisibility(isShown: isExpanded, layout: layout, fade: contentFade,
                                    blurRadius: blurRadius))
    }

    private var blurRadius: CGFloat { reduceMotion ? 0 : IslandChrome.blurRadius }
    private var contentFade: Animation { reduceMotion ? IslandChrome.reducedMotionFade : IslandChrome.fade }
}

extension EnvironmentValues {
    /// Whether compact content has a camera housing between its two sides. A
    /// floating pill is lower and has no gap to leave.
    @Entry var isBesideNotch = true
}

/// For content that replaces other content in the same place, as on the iPhone.
struct BlurFade: Transition {
    let radius: CGFloat

    func body(content: Content, phase: TransitionPhase) -> some View {
        content
            .blur(radius: phase.isIdentity ? 0 : radius)
            .opacity(phase.isIdentity ? 1 : 0)
    }
}

private struct ContentVisibility: ViewModifier {
    let isShown: Bool
    let layout: IslandLayout
    let fade: Animation
    let blurRadius: CGFloat

    func body(content: Content) -> some View {
        let isSharp = isShown && layout.isContentVisible
        content
            .blur(radius: isSharp ? 0 : blurRadius)
            .animation(IslandChrome.focus, value: isSharp)
            .opacity(isShown ? 1 : 0)
            .animation(fade, value: isShown)
            .opacity(layout.isContentVisible ? 1 : 0)
            .animation(fade, value: layout.isContentVisible)
            // Hidden content lies over the visible one and must not take its clicks.
            .allowsHitTesting(isShown)
    }
}

/// Interpolates the size as one value and recomputes the path and clip at each
/// step. Separate frame and shape animations would stretch the shape instead.
private struct NotchedSurface<Content: View, Switcher: View>: View, Animatable {
    var bodyWidth: CGFloat
    var bodyHeight: CGFloat
    let topInset: CGFloat
    let housingWidth: CGFloat
    let content: Content
    let switcher: Switcher

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(bodyWidth, bodyHeight) }
        set {
            bodyWidth = newValue.first
            bodyHeight = newValue.second
        }
    }

    var body: some View {
        let shape = IslandShape(shoulder: IslandChrome.shoulder, topInset: topInset, housingWidth: housingWidth)
        shape.fill(.black)
            .overlay(alignment: .top) { content }
            .overlay(alignment: .bottom) { switcher }
            .clipShape(shape)
            .frame(width: max(0, bodyWidth) + 2 * IslandChrome.shoulder,
                   height: topInset + max(0, bodyHeight))
            // This view already supplies the interpolated geometry. Its frame
            // and clip must use it directly, without starting more animations.
            .transaction { $0.animation = nil }
    }
}
