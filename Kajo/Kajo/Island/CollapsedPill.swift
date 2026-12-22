import KajoAgents
import SwiftUI

/// What the collapsed island says: one marker, one line, and a count of anything
/// else waiting.
///
/// Every string comes out of `CollapsedState`, which is built from a project name
/// plus a fixed phrase. No agent text reaches this surface, so there is nothing
/// here to sanitise and no way to forget to.
struct CollapsedPill: View {

    let state: CollapsedState

    var body: some View {
        content(Appearance(state: state))
    }

    @ViewBuilder
    private func content(_ look: Appearance) -> some View {
        if let text = look.text {
            HStack(spacing: 5) {
                marker(look)

                Text(text)
                    .font(.system(size: 11, weight: .medium).monospacedDigit())
                    .foregroundStyle(Color.white.opacity(look.textOpacity))
                    .lineLimit(1)
                    .truncationMode(.tail)

                Spacer(minLength: 0)

                if look.overflow > 0 {
                    Text("+\(look.overflow)")
                        .font(.system(size: 10, weight: .semibold).monospacedDigit())
                        .foregroundStyle(Color.white.opacity(0.7))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(Color.white.opacity(0.15)))
                }
            }
            .padding(.horizontal, 9)
        } else {
            marker(look)
        }
    }

    @ViewBuilder
    private func marker(_ look: Appearance) -> some View {
        if look.showsCheck {
            Image(systemName: "checkmark")
                .font(.system(size: 8, weight: .bold))
                .foregroundStyle(look.markerColor)
        } else {
            Circle()
                .fill(look.markerColor)
                .frame(width: look.markerSize, height: look.markerSize)
        }
    }
}

/// How one state looks, as a table rather than as branches spread through the
/// view. The distinction that matters is the last two attention cases: a failure
/// the provider reported gets colour, and a failure Kajo merely suspects gets
/// grey. Presenting a guess as urgently as a fact trains the user to distrust
/// the urgent one.
private struct Appearance {

    var text: String?
    var textOpacity: Double = 0.6
    var markerColor: Color = .white.opacity(0.35)
    var markerSize: CGFloat = 5
    var showsCheck = false
    var overflow = 0

    init(state: CollapsedState) {
        switch state {
        case .idle:
            // A dim dot and nothing else. This is the state the island should
            // spend nearly all of its life in.
            break

        case .active(let count):
            text = "\(count) active"
            textOpacity = 0.55
            markerColor = .white.opacity(0.5)

        case .attention(let headline, let overflow, .providerConfirmed):
            text = headline
            textOpacity = 0.95
            markerColor = .orange
            markerSize = 6
            self.overflow = overflow

        case .attention(let headline, let overflow, .inferred):
            text = headline
            textOpacity = 0.7
            markerColor = .white.opacity(0.45)
            markerSize = 6
            self.overflow = overflow

        case .completion(let text):
            self.text = text
            markerColor = .white.opacity(0.5)
            showsCheck = true
        }
    }
}
