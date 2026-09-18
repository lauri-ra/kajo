import KajoKit
import SwiftUI

/// Fixed AppKit stage, animated SwiftUI body. Text is laid out at its natural
/// size and clipped during the morph, never scaled with the hosting view.
struct IslandView: View, Equatable {
    let state: CollapsedState
    let queue: ExpandedQueue
    let bodyWidth: CGFloat
    let bodyHeight: CGFloat
    let topInset: CGFloat
    let offset: CGFloat
    let notched: Bool
    let visible: Bool
    let contentVisible: Bool
    let reduceMotion: Bool

    var body: some View {
        surface
            .frame(width: bodyWidth + (notched ? 2 * IslandChrome.shoulder : 0), height: topInset + bodyHeight)
            .shadow(color: .black.opacity(0.35), radius: 10, x: 0, y: 4)
            .opacity(visible ? 1 : 0)
            .offset(y: offset)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .animation(reduceMotion ? nil : IslandChrome.widthMotion, value: bodyWidth)
            .animation(reduceMotion ? nil : IslandChrome.motion, value: bodyHeight)
            .animation(reduceMotion ? nil : IslandChrome.travel, value: offset)
            .animation(reduceMotion ? IslandChrome.reducedMotionFade : IslandChrome.surfaceFade, value: visible)
            .accessibilityHidden(!visible)
    }

    @ViewBuilder private var surface: some View {
        if notched {
            let shape = IslandShape(shoulder: IslandChrome.shoulder, topInset: topInset)
            shape.fill(.black).overlay { presentations }.clipShape(shape)
        } else {
            let shape = RoundedRectangle(cornerRadius: queue.isExpanded ? 18 : 36, style: .continuous)
            shape.fill(.black).overlay { presentations }.clipShape(shape)
        }
    }

    private var presentations: some View {
        ZStack(alignment: .top) {
            CollapsedPill(state: state)
                .frame(width: 280, height: notched ? 24 : 36)
                .opacity(queue.isExpanded ? 0 : 1)
            ScrollView {
                ExpandedIsland(queue: queue)
                    .frame(width: ExpandedIslandMetrics.width)
            }
            .scrollIndicators(.hidden)
            .opacity(queue.isExpanded ? 1 : 0)
        }
        .padding(.top, topInset)
        .opacity(contentVisible ? 1 : 0)
        .animation(reduceMotion ? IslandChrome.reducedMotionFade : IslandChrome.fade, value: contentVisible)
        .animation(reduceMotion ? IslandChrome.reducedMotionFade : IslandChrome.fade, value: queue.isExpanded)
    }
}
