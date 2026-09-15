import KajoKit
import SwiftUI

/// The island, drawn inside a stage that is bigger than it and never moves.
///
/// Holding the hosting view's frame still is what lets the island animate: a
/// frame animated by AppKit scales its content instead of laying it out again.
/// The controller still decides the size and hands it down — nothing here is
/// measured and reported back.
struct IslandView: View {

    let state: CollapsedState
    let buckets: [AttentionBucket]
    let isExpanded: Bool

    /// The body's width, not counting the shoulders.
    let bodyWidth: CGFloat

    /// How far it reaches below the housing — the only part anyone sees.
    let drop: CGFloat

    /// The housing band at the top, which has no pixels behind it.
    let topInset: CGFloat

    var body: some View {
        island
            .frame(width: bodyWidth + 2 * IslandChrome.shoulder, height: topInset + drop)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .animation(IslandChrome.motion, value: bodyWidth)
            .animation(IslandChrome.motion, value: drop)
    }

    private var island: some View {
        let shape = IslandShape(shoulder: IslandChrome.shoulder, topInset: topInset)

        return shape
            .fill(Color.black)
            .overlay { presentations }
            // So content laid out for the final size does not spill out while
            // the island is still growing.
            .clipShape(shape)
            .shadow(color: .black.opacity(0.45), radius: 12, x: 0, y: 5)
    }

    /// Both presentations, cross-fading. Swapping outright would blank the card
    /// before the shape had started to shrink.
    private var presentations: some View {
        ZStack(alignment: .top) {
            CollapsedPill(state: state)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .opacity(isExpanded ? 0 : 1)

            ExpandedIsland(buckets: buckets)
                .opacity(isExpanded ? 1 : 0)
        }
        .padding(.top, topInset)
        .padding(.horizontal, IslandChrome.shoulder)
        .animation(IslandChrome.fade, value: isExpanded)
    }
}

#Preview {
    VStack(spacing: 0) {
        IslandView(
            state: .attention(
                headline: "auth-api needs approval",
                overflow: 2,
                confidence: .providerConfirmed
            ),
            buckets: [],
            isExpanded: false,
            bodyWidth: 280,
            drop: 24,
            topInset: 32
        )
        .frame(width: 442, height: 120)
    }
    .background(Color.gray)
}
