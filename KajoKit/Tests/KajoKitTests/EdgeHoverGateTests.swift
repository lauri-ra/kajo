import Foundation
import Testing
import KajoKit

private let start = Date(timeIntervalSince1970: 1_000_000)

@Suite("External edge recovery")
struct EdgeHoverGateTests {
    @Test func stationaryPointerRevealsLipAfterQuarterSecondThenQueueShortlyAfter() {
        var gate = EdgeHoverGate()
        sample(&gate, at: 0, sensor: true)
        sample(&gate, at: 0.249, sensor: true)
        #expect(gate.stage == .hidden)
        #expect(gate.wantsSampling)
        sample(&gate, at: 0.25, sensor: true)
        #expect(gate.stage == .lip)
        sample(&gate, at: 0.399, sensor: true)
        #expect(gate.stage == .lip)
        sample(&gate, at: 0.401, sensor: true)
        #expect(gate.stage == .queue)
    }

    @Test func movingDownOntoLipKeepsTheSecondDwell() {
        var gate = EdgeHoverGate()
        sample(&gate, at: 0, sensor: true)
        sample(&gate, at: 0.25, sensor: true)
        sample(&gate, at: 0.3, lip: true)
        #expect(gate.stage == .lip)
        sample(&gate, at: 0.401, lip: true)
        #expect(gate.stage == .queue)
    }

    @Test func futureLipAndTravelCorridorCannotOpenHiddenQueue() {
        var gate = EdgeHoverGate()
        sample(&gate, at: 0, lip: true, queue: true)
        sample(&gate, at: 3, lip: true, queue: true)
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
        #expect(gate.stage == .lip)
    }

    @Test func leavingLipKeepsGraceButRestartsSecondDwell() {
        var gate = EdgeHoverGate()
        sample(&gate, at: 0, sensor: true)
        sample(&gate, at: 0.25, sensor: true)
        sample(&gate, at: 0.45)
        #expect(gate.stage == .lip)
        sample(&gate, at: 0.55, lip: true)
        sample(&gate, at: 0.69, lip: true)
        #expect(gate.stage == .lip)
        sample(&gate, at: 0.701, lip: true)
        #expect(gate.stage == .queue)
    }

    @Test func leavingLipRetractsWithoutOpeningQueue() {
        var gate = EdgeHoverGate()
        sample(&gate, at: 0, sensor: true)
        sample(&gate, at: 0.25, sensor: true)
        sample(&gate, at: 0.45, queue: true)
        sample(&gate, at: 0.81, queue: true)
        #expect(gate.stage == .hidden)
        #expect(!gate.wantsSampling)
    }

    @Test func expandedQueueAllowsTravelAndClosesDirectlyToHidden() {
        var gate = EdgeHoverGate()
        gate.openQueue()
        sample(&gate, at: 0, queue: true)
        sample(&gate, at: 5, queue: true)
        #expect(gate.stage == .queue)
        sample(&gate, at: 6)
        #expect(gate.stage == .queue)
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
                        sensor: Bool = false, lip: Bool = false, queue: Bool = false) {
        gate.update(pointerInSensor: sensor, pointerOnLip: lip, pointerInQueueRegion: queue,
                    now: start.addingTimeInterval(time))
    }
}
