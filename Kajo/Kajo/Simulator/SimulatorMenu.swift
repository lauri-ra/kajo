import KajoAgents
import SwiftUI

/// The menu-bar half of the simulator: one item per branch the island can take.
///
/// It doubles as the recovery surface the plan asks the menu bar to be — if the
/// island is covered by a higher window or on a display that vanished, this is
/// still readable.
struct SimulatorMenu: View {

    let store: AttentionStore
    let simulator: EventSimulator

    var body: some View {
        Text(readout(for: store.collapsed))

        Divider()

        Button("Start a session") { simulator.startSession() }
            .disabled(!simulator.canStartSession)

        Button("Simulate approval") { simulator.requestApproval() }
        Button("Simulate input request") { simulator.requestInput() }
        Button("Simulate failure") { simulator.reportFailure() }
        Button("Simulate stalled session") { simulator.reportStall() }
        Button("Simulate completion") { simulator.completeTurn() }

        Divider()

        Button(simulator.isQueueDemoRunning ? "Restart timed queue demo" : "Run timed queue demo") {
            simulator.runQueueDemo()
        }
        Text("Resets queue · Hover over the island for 15 seconds")

        Divider()

        // The clock is otherwise invisible: a real request waits ten minutes
        // before expiring, and nothing on screen shows that it is being counted.
        Button("Simulate approval expiring in \(Int(EventSimulator.demoExpiry))s") {
            simulator.requestApproval(expiresIn: EventSimulator.demoExpiry)
        }

        Button("Resolve newest request") { simulator.resolveNewestRequest() }
            .disabled(!simulator.hasResolvableRequest)

        Button("End newest session") { simulator.endNewestSession() }
            .disabled(!simulator.hasLiveSession)

        Button("Reset everything") { simulator.reset() }
    }

    /// The island's current state in words. Deliberately more literal than the
    /// island itself: this is for checking that what the pill drew is what the
    /// resolver actually decided.
    private func readout(for state: CollapsedState) -> String {
        switch state {
        case .idle:
            "Island: ambient"
        case .active(let count):
            "Island: \(count) active"
        case .attention(let headline, let overflow, let confidence):
            "Island: \(headline)"
                + (overflow > 0 ? " +\(overflow)" : "")
                + " (\(confidence == .inferred ? "guess" : "confirmed"))"
        case .completion(let text):
            "Island: \(text)"
        }
    }
}
