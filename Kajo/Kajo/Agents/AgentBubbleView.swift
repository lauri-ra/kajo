import KajoAgents
import SwiftUI

/// How many agents are at work, in orange when one waits for the user.
struct AgentBubbleView: View {
    let tally: AgentTally
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Text(tally.count, format: .number)
            .font(.system(size: 13, weight: .semibold, design: .rounded))
            .foregroundStyle(tally.needsYou ? .orange : .white)
            .contentTransition(reduceMotion ? .opacity : .numericText(value: Double(tally.count)))
            .animation(IslandChrome.fade, value: tally)
    }
}
