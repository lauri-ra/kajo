import Foundation
import Testing
import KajoIsland

private let start = Date(timeIntervalSince1970: 1_000_000)

@Suite("External edge recovery")
struct EdgeHoverGateTests {
    @Test func stationaryPointerRevealsPeekAfterQuarterSecondThenExpandsShortlyAfter() {
        var gate = EdgeHoverGate()
        sample(&gate, at: 0, sensor: true)
        sample(&gate, at: 0.249, sensor: true)
        #expect(gate.stage == .hidden)
        #expect(gate.wantsSampling)
        sample(&gate, at: 0.25, sensor: true)
        #expect(gate.stage == .peek)
        sample(&gate, at: 0.399, sensor: true)
        #expect(gate.stage == .peek)
        sample(&gate, at: 0.401, sensor: true)
        #expect(gate.stage == .expanded)
    }

    @Test func movingDownOntoPeekKeepsTheSecondDwell() {
        var gate = EdgeHoverGate()
        sample(&gate, at: 0, sensor: true)
        sample(&gate, at: 0.25, sensor: true)
        sample(&gate, at: 0.3, peek: true)
        #expect(gate.stage == .peek)
        sample(&gate, at: 0.401, peek: true)
        #expect(gate.stage == .expanded)
    }

    @Test func futurePeekAndTravelCorridorCannotExpandHiddenIsland() {
        var gate = EdgeHoverGate()
        sample(&gate, at: 0, peek: true, expanded: true)
        sample(&gate, at: 3, peek: true, expanded: true)
        #expect(gate.stage == .hidden)
        #expect(!gate.wantsSampling)
    }

    @Test func interruptedFirstDwellStartsOver() {
        var gate = EdgeHoverGate()
        sample(&gate, at: 0, sensor: true)
        sample(&gate, at: 0.2)
        #expect(gate.stage == .hidden)
        #expect(!gate.wantsSampling)
        sample(&gate, at: 1, sensor: true)
        sample(&gate, at: 1.24, sensor: true)
        #expect(gate.stage == .hidden)
        sample(&gate, at: 1.25, sensor: true)
        #expect(gate.stage == .peek)
    }

    @Test func leavingPeekKeepsGraceButRestartsSecondDwell() {
        var gate = EdgeHoverGate()
        sample(&gate, at: 0, sensor: true)
        sample(&gate, at: 0.25, sensor: true)
        sample(&gate, at: 0.45)
        #expect(gate.stage == .peek)
        sample(&gate, at: 0.55, peek: true)
        sample(&gate, at: 0.69, peek: true)
        #expect(gate.stage == .peek)
        sample(&gate, at: 0.701, peek: true)
        #expect(gate.stage == .expanded)
    }

    @Test func leavingPeekRetractsWithoutExpanding() {
        var gate = EdgeHoverGate()
        sample(&gate, at: 0, sensor: true)
        sample(&gate, at: 0.25, sensor: true)
        sample(&gate, at: 0.45, expanded: true)
        sample(&gate, at: 0.81, expanded: true)
        #expect(gate.stage == .hidden)
        #expect(!gate.wantsSampling)
    }

    @Test func expandedIslandAllowsTravelAndClosesDirectlyToHidden() {
        var gate = EdgeHoverGate()
        gate.openExpanded()
        sample(&gate, at: 0, expanded: true)
        sample(&gate, at: 5, expanded: true)
        #expect(gate.stage == .expanded)
        sample(&gate, at: 6)
        #expect(gate.stage == .expanded)
        sample(&gate, at: 6.36)
        #expect(gate.stage == .hidden)
        #expect(!gate.wantsSampling)
    }

    @Test func resetCancelsBothDwells() {
        var gate = EdgeHoverGate()
        sample(&gate, at: 0, sensor: true)
        sample(&gate, at: 0.25, sensor: true)
        gate.reset()
        sample(&gate, at: 0.5, sensor: true)
        sample(&gate, at: 0.74, sensor: true)
        #expect(gate.stage == .hidden)
    }

    private func sample(_ gate: inout EdgeHoverGate, at time: TimeInterval,
                        sensor: Bool = false, peek: Bool = false, expanded: Bool = false) {
        gate.update(pointerInSensor: sensor, pointerOnPeek: peek, pointerInExpandedRegion: expanded,
                    now: start.addingTimeInterval(time))
    }
}
