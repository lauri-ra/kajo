import SwiftUI

/// Rows the user can drag into a new order, or move with the arrow buttons.
///
/// The row follows the pointer and the others make room at once. The system's
/// drag and drop shows nothing in the list until the row is dropped.
struct ReorderableRows<ID: Hashable, Row: View>: View {
    let ids: [ID]
    let title: (ID) -> String

    /// Called once per move, when the row is let go.
    let move: (ID, Int) -> Void
    @ViewBuilder let row: (ID) -> Row

    @State private var drag: (id: ID, distance: CGFloat)?
    @GestureState private var isPressed = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Fixed, so the new place follows from the distance alone.
    private let height: CGFloat = 38
    private var motion: Animation? { reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.85) }

    var body: some View {
        VStack(spacing: 0) {
            ForEach(ids, id: \.self) { id in
                let index = ids.firstIndex(of: id) ?? 0, isDragged = drag?.id == id
                line(id, at: index)
                    .background {
                        RoundedRectangle(cornerRadius: 8).fill(.background)
                            .overlay(.quaternary, in: .rect(cornerRadius: 8))
                            .shadow(color: .black.opacity(0.3), radius: 6, y: 2)
                            .opacity(isDragged ? 1 : 0)
                    }
                    .offset(y: isDragged ? drag?.distance ?? 0 : room(at: index))
                    .animation(isDragged ? nil : motion, value: target)
                    .zIndex(isDragged ? 1 : 0)
                    .gesture(dragging(id))
            }
        }
        .background(.quaternary.opacity(0.4), in: .rect(cornerRadius: 8))
        .animation(motion, value: ids)
        // A drag can be cut off without ending, such as when the window closes.
        .onChange(of: isPressed) { if !$1, drag != nil { drag = nil } }
    }

    private func line(_ id: ID, at index: Int) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "line.3.horizontal").foregroundStyle(.tertiary)
                .accessibilityHidden(true)
            row(id)
            Button { move(id, index - 1) } label: { Image(systemName: "chevron.up") }
                .disabled(index == 0)
                .accessibilityLabel("Move \(title(id)) up")
            Button { move(id, index + 1) } label: { Image(systemName: "chevron.down") }
                .disabled(index == ids.count - 1)
                .accessibilityLabel("Move \(title(id)) down")
        }
        .buttonStyle(.borderless)
        .padding(.horizontal, 12)
        .frame(height: height)
        .contentShape(.rect)
    }

    /// Measured in the window, because the row itself moves along.
    private func dragging(_ id: ID) -> some Gesture {
        DragGesture(minimumDistance: 3, coordinateSpace: .global)
            .updating($isPressed) { _, pressed, _ in pressed = true }
            .onChanged {
                // Stops at the ends of the list.
                let start = CGFloat(ids.firstIndex(of: id) ?? 0) * height
                let end = CGFloat(ids.count - 1) * height
                drag = (id, min(max(-start, $0.translation.height), end - start))
            }
            .onEnded { _ in
                let destination = target
                withAnimation(motion) {
                    drag = nil
                    if let destination, destination != ids.firstIndex(of: id) { move(id, destination) }
                }
            }
    }

    /// Where the dragged row would land now.
    private var target: Int? {
        guard let drag, let start = ids.firstIndex(of: drag.id) else { return nil }
        return min(max(0, start + Int((drag.distance / height).rounded())), ids.count - 1)
    }

    /// How far a row steps aside for the one being dragged.
    private func room(at index: Int) -> CGFloat {
        guard let drag, let target, let start = ids.firstIndex(of: drag.id) else { return 0 }
        if start < index, index <= target { return -height }
        if target <= index, index < start { return height }
        return 0
    }
}
