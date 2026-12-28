import KajoIsland
import SwiftUI

/// Fixed AppKit stage, animated SwiftUI body. Text is laid out at its natural
/// size and clipped during the morph, never scaled with the hosting view.
struct IslandView: View, Equatable {
    var layout: IslandLayout?
    var isExpanded = false
    var reduceMotion = false
    var increasesContrast = false

    /// False when `compact` only holds what was last shown. Fading that out while
    /// the open view fades in would flash an old alert.
    var isCompactShown = false
    var compact = IslandSlot()
    var compactFrame: CGRect = .zero
    var expanded = IslandSlot()
    var isSwitching = false
    var switcher = IslandSwitcher()

    /// Set while a swipe moves between `expanded` and `secondPage`.
    var pages: PageSwipe?
    var secondPage: IslandSlot?
    var isFollowingFingers = false

    /// The second activity. Like `compact`, it stays after it hides so that it can fade out.
    var bubble = IslandSlot()
    var isBubbleShown = false
    var isBubbleHovered = false

    var body: some View {
        if let layout {
            // Side by side in code, because a view attached to the island is placed by the size
            // the island will have, not the one it has while it moves.
            ZStack(alignment: .top) {
                bubbleSurface(layout)
                surface(layout)
            }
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
                .environment(\.increasesContrast, increasesContrast)
        }
    }

    @ViewBuilder private func surface(_ layout: IslandLayout) -> some View {
        let size = layout.bodySize
        if layout.hasHousing {
            NotchedSurface(bodyWidth: size.width, bodyHeight: size.height, shift: layout.bodyShift,
                           topInset: layout.topInset, housingWidth: layout.housingWidth,
                           content: content(layout), switcher: switcherContent(layout))
                .animation(surfaceMotion, value: [size.width, size.height, layout.bodyShift])
        } else {
            // The radius is limited to half the height, so a low pill has round
            // ends and becomes a card as it grows.
            let shape = RoundedRectangle(cornerRadius: IslandChrome.expandedRadius, style: .continuous)
            shape.fill(.black)
                // The content keeps its place on the screen.
                .overlay(alignment: .top) { content(layout).offset(x: -layout.bodyShift) }
                .overlay(alignment: .bottom) { switcherContent(layout) }
                .clipShape(shape)
                .frame(width: size.width, height: size.height)
                .animation(surfaceMotion, value: size)
                .offset(x: layout.bodyShift)
                .animation(reduceMotion ? nil : IslandChrome.motion, value: layout.bodyShift)
        }
    }

    @ViewBuilder private func bubbleSurface(_ layout: IslandLayout) -> some View {
        let surface = BubbleSurface(
            bodySize: layout.bodySize, bodyShift: layout.bodyShift, centreX: layout.bubbleCentre.x, centreY: layout.bubbleCentre.y,
            hasHousing: layout.hasHousing, isHovered: isBubbleHovered && !reduceMotion, content: bubbleContent
        )
        .allowsHitTesting(isBubbleShown)
        .accessibilityHidden(!isBubbleShown)
        if reduceMotion {
            // Removed instead of moved, so it fades where it was.
            ZStack {
                if isBubbleShown { surface.transition(.opacity) }
            }
            .animation(IslandChrome.reducedMotionFade, value: isBubbleShown)
        } else {
            surface.animation(IslandChrome.motion, value: [layout.bodySize.width, layout.bodySize.height, layout.bodyShift, layout.bubbleCentre.x])
        }
    }

    private var bubbleContent: some View {
        ZStack {
            bubble.view
                .id(bubble.activity)
                .transition(BlurFade(radius: blurRadius))
        }
        .animation(contentFade, value: bubble.activity)
        .blur(radius: isBubbleShown ? 0 : blurRadius)
        .animation(IslandChrome.focus, value: isBubbleShown)
        .opacity(isBubbleShown ? 1 : 0)
        .animation(contentFade, value: isBubbleShown)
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
        .environment(\.hasBubble, isBubbleShown)
        .animation(contentFade, value: compact.activity)
        .modifier(ContentVisibility(isShown: isCompactShown, layout: layout, fade: contentFade,
                                    blurRadius: blurRadius))
    }

    private func expandedContent(_ layout: IslandLayout) -> some View {
        ZStack(alignment: .top) {
            ForEach([expanded] + (secondPage.map { [$0] } ?? []), id: \.activity) { slot in
                ScrollView {
                    slot.view
                        .frame(width: slot.width)
                }
                .scrollIndicators(.hidden)
                .frame(width: slot.width)
                .modifier(PageSlide(x: slideOffset(of: slot)))
                .animation(surfaceMotion, value: slideOffset(of: slot))
                // A page that slides in is already sharp.
                .transition(pages == nil ? AnyTransition(BlurFade(radius: blurRadius)) : .identity)
            }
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

    private func slideOffset(of slot: IslandSlot) -> CGFloat {
        guard let pages else { return 0 }
        return slot.activity == pages.from ? pages.fromOffset : slot.activity == pages.to ? pages.toOffset : 0
    }

    private var surfaceMotion: Animation? {
        if isFollowingFingers { return IslandChrome.following }
        return reduceMotion ? nil : IslandChrome.motion
    }

    private var blurRadius: CGFloat { reduceMotion ? 0 : IslandChrome.blurRadius }
    private var contentFade: Animation { reduceMotion ? IslandChrome.reducedMotionFade : IslandChrome.fade }
}

extension EnvironmentValues {
    /// Whether compact content has a camera housing between its two sides. A
    /// floating pill is lower and has no gap to leave.
    @Entry var isBesideNotch = true

    /// Whether a second activity has taken the island's right side.
    @Entry var hasBubble = false
}

/// For the right side of compact content, which makes room for the bubble.
struct YieldsToBubble: ViewModifier {
    @Environment(\.hasBubble) private var hasBubble
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .blur(radius: hasBubble && !reduceMotion ? IslandChrome.blurRadius : 0)
            .opacity(hasBubble ? 0 : 1)
            .animation(reduceMotion ? IslandChrome.reducedMotionFade : IslandChrome.fade, value: hasBubble)
    }
}

/// Moves a page without laying it out again.
private struct PageSlide: GeometryEffect {
    var x: CGFloat
    var animatableData: CGFloat {
        get { x }
        set { x = newValue }
    }

    func effectValue(size: CGSize) -> ProjectionTransform { ProjectionTransform(CGAffineTransform(translationX: x, y: 0)) }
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
    var shift: CGFloat
    let topInset: CGFloat
    let housingWidth: CGFloat
    let content: Content
    let switcher: Switcher

    var animatableData: AnimatablePair<AnimatablePair<CGFloat, CGFloat>, CGFloat> {
        get { AnimatablePair(AnimatablePair(bodyWidth, bodyHeight), shift) }
        set {
            bodyWidth = newValue.first.first
            bodyHeight = newValue.first.second
            shift = newValue.second
        }
    }

    var body: some View {
        let shape = IslandShape(shoulder: IslandChrome.shoulder, topInset: topInset, housingWidth: housingWidth)
        shape.fill(.black)
            // The content keeps its place on the screen.
            .overlay(alignment: .top) { content.offset(x: -shift) }
            .overlay(alignment: .bottom) { switcher }
            .clipShape(shape)
            .frame(width: max(0, bodyWidth) + 2 * IslandChrome.shoulder,
                   height: topInset + max(0, bodyHeight))
            .offset(x: shift)
            // This view already supplies the interpolated geometry. Its frame
            // and clip must use it directly, without starting more animations.
            .transaction { $0.animation = nil }
    }
}
