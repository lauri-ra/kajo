import KajoKit
import SwiftUI

/// The island's whole surface: one black shape with whichever presentation the
/// island is currently in drawn into the part of it that has pixels.
///
/// The frame it is given starts at the screen's top edge and contains the camera
/// housing's cutout, so everything readable sits in the bottom `visibleDrop`
/// points — the rest is a hole with no display behind it, and anything drawn
/// there is never seen.
struct IslandView: View {

    let state: CollapsedState
    let buckets: [AttentionBucket]
    let isExpanded: Bool

    /// How far the island reaches below the housing, and therefore the only band
    /// of it anyone can read.
    let visibleDrop: CGFloat

    var body: some View {
        // Square on top so the shape meets the screen's own top edge flush. A
        // rounded top corner would open a gap either side and give away that the
        // island is a separate thing sitting under the hardware.
        UnevenRoundedRectangle(
            bottomLeadingRadius: cornerRadius,
            bottomTrailingRadius: cornerRadius
        )
        .fill(Color.black)
        .overlay(alignment: .bottom) {
            content.frame(height: visibleDrop)
        }
    }

    @ViewBuilder
    private var content: some View {
        if isExpanded {
            ExpandedIsland(buckets: buckets)
        } else {
            CollapsedPill(state: state)
        }
    }

    private var cornerRadius: CGFloat { isExpanded ? 16 : 8 }
}

#Preview {
    VStack(spacing: 12) {
        IslandView(state: .idle, buckets: [], isExpanded: false, visibleDrop: 14)
            .frame(width: 185, height: 46)

        IslandView(
            state: .attention(headline: "auth-api needs approval", overflow: 2, confidence: .providerConfirmed),
            buckets: [],
            isExpanded: false,
            visibleDrop: 24
        )
        .frame(width: 280, height: 56)
    }
    .padding()
    .background(Color.gray)
}
