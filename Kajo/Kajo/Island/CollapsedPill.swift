import SwiftUI

/// The resting island: dim enough to ignore, present enough to notice moving.
///
/// Only the bottom corners are rounded, because the top edge is flush against
/// the camera housing and rounding it would open a gap that gives away that the
/// island is a separate thing sitting under the hardware.
///
/// It draws no provider text by design. Nothing an agent says reaches this view,
/// so there is no untrusted string to sanitise on the ambient surface.
struct CollapsedPill: View {

    private var shape: UnevenRoundedRectangle {
        UnevenRoundedRectangle(bottomLeadingRadius: 8, bottomTrailingRadius: 8)
    }

    var body: some View {
        shape
            .fill(Color.black)
            .overlay {
                Circle()
                    .fill(Color.white.opacity(0.35))
                    .frame(width: 5, height: 5)
            }
    }
}
