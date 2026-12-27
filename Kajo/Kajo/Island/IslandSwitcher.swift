import KajoIsland
import SwiftUI

/// The row along the bottom of the open island for moving between activities.
/// Along the bottom, it can appear while the island is open without pushing
/// anything out from under the pointer.
struct IslandSwitcher: View, Equatable {
    struct Item: Equatable, Identifiable {
        let id: ActivityID
        let title: String
        let symbolName: String
    }

    var items: [Item] = []
    var selected: ActivityID?
    var select: (ActivityID) -> Void = { _ in }

    /// With one activity there is nothing to switch to.
    var isShown: Bool { items.count > 1 }

    static func == (a: Self, b: Self) -> Bool { a.items == b.items && a.selected == b.selected }

    var body: some View {
        HStack(spacing: 4) {
            ForEach(items) { item in
                Button { select(item.id) } label: {
                    Image(systemName: item.symbolName)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.faint(item.id == selected ? 1 : 0.45))
                        .frame(width: 34, height: 22)
                        .background(item.id == selected ? AnyShapeStyle(.track(0.18)) : AnyShapeStyle(.clear), in: .capsule)
                        .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .help(item.title)
                .accessibilityLabel(item.title)
                .accessibilityAddTraits(item.id == selected ? .isSelected : [])
            }
        }
        .frame(height: IslandLayout.switcherHeight, alignment: .top)
    }
}
