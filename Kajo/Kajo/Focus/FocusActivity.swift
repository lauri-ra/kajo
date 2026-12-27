import AppKit
import KajoFocus
import KajoIsland
import SwiftUI

/// Shows a Focus turning on or off. The only type that knows both sides.
final class FocusActivity: IslandActivity {
    let id = ActivityID(rawValue: "focus")
    let title = "Focus"
    let symbolName = "moon.fill"
    let expandedWidth: CGFloat = 0
    private(set) var revision = 0

    private let monitor = FocusMonitor()
    private weak var island: IslandController?

    /// Kept after the alert ends, so there is something to fade out.
    private var lastShown = FocusDisplay(mode: .unknown, isOn: false) {
        didSet { if lastShown != oldValue { revision += 1 } }
    }

    func start(on island: IslandController) {
        self.island = island
        monitor.onChange = { [weak self] isOn, change in
            guard let self else { return }
            // Without the log, the one that was turned on is the best guess for
            // which was turned off.
            let mode = isOn ? change?.current : change?.previous ?? (lastShown.isOn ? lastShown.mode : nil)
            show(mode ?? .unknown, isOn: isOn)
        }
    }

    func enabledDidChange(_ isEnabled: Bool) {
        if isEnabled { monitor.start() } else { monitor.stop() }
    }

    func compactView(for content: IslandPresentation.Content) -> AnyView { AnyView(FocusCompactView(focus: lastShown)) }
    func expandedView() -> AnyView { AnyView(EmptyView()) }
    func expandedViewDidChange(isOpen: Bool, now: Date) {}

    private func show(_ mode: FocusMode, isOn: Bool) {
        let now = Date.now
        lastShown = FocusDisplay(mode: mode, isOn: isOn)
        island?.change(now: now) {
            // One identifier for all, so the latest change replaces the one on screen.
            $0.arrive(IslandAlert(id: "focus", urgency: .passive, hold: 2.5, repeatExtendsHold: true,
                                  layout: .besideNotch(sideWidth: FocusCompactView.sideWidth)), from: id, now: now)
        }
    }
}

struct FocusDisplay: Equatable {
    let mode: FocusMode
    let isOn: Bool

    /// The user can pick any symbol, including ones that are not public.
    var symbolName: String {
        NSImage(systemSymbolName: mode.symbolName, accessibilityDescription: nil) == nil
            ? FocusMode.unknown.symbolName : mode.symbolName
    }

    var style: AnyShapeStyle { isOn ? AnyShapeStyle(color) : AnyShapeStyle(.faint(0.55)) }

    private var color: Color {
        switch mode.colorName {
        case "systemRedColor": .red
        case "systemOrangeColor": .orange
        case "systemYellowColor": .yellow
        case "systemGreenColor": .green
        case "systemMintColor": .mint
        case "systemTealColor": .teal
        case "systemCyanColor": .cyan
        case "systemBlueColor": .blue
        case "systemPurpleColor": .purple
        case "systemPinkColor": .pink
        case "systemBrownColor": .brown
        case "systemGrayColor": .gray
        default: .indigo
        }
    }
}

/// Like the iPhone's: the Focus on the left and whether it is on on the right.
struct FocusCompactView: View {
    static let sideWidth: CGFloat = 44

    let focus: FocusDisplay

    var body: some View {
        HStack {
            Image(systemName: focus.symbolName)
            Spacer()
            Text(focus.isOn ? "On" : "Off")
        }
        .font(.system(size: 12, weight: .semibold))
        .foregroundStyle(focus.style)
        // The system colours are made for either appearance, and the island is black.
        .environment(\.colorScheme, .dark)
        .padding(.horizontal, 12)
        .accessibilityElement()
        .accessibilityLabel("\(focus.mode.name) \(focus.isOn ? "on" : "off")")
    }
}
