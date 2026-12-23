import SwiftUI

/// The frame every Settings tab shares. macOS resizes the window to fit the
/// tab, so tabs of different heights would make it jump on every switch.
struct SettingsPage<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) { content }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(24)
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(width: 520, height: 440)
    }
}
