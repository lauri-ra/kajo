import Foundation
import Testing

import KajoKit

private let start = Date(timeIntervalSince1970: 1_000_000)

/// Samples the gate at a fixed cadence, which is how the app drives it. The
/// offsets are multiplied rather than accumulated: adding 0.05 five times does
/// not land on 0.25, and a test that missed its own deadline by a rounding error
/// would look like a broken gate.
private func hold(
    _ gate: inout HoverGate,
    inside: Bool,
    for duration: TimeInterval,
    from now: Date,
    step: TimeInterval = 0.05
) -> Date {
    let samples = max(Int((duration / step).rounded()), 1)

    for sample in 0...samples {
        gate.update(pointerIsInside: inside, now: now.addingTimeInterval(Double(sample) * step))
    }

    return now.addingTimeInterval(Double(samples) * step)
}

@Suite("HoverGate opening")
struct HoverGateOpeningTests {

    @Test func aClosedGateStartsClosed() {
        let gate = HoverGate()

        #expect(!gate.isOpen)
        #expect(!gate.wantsSampling)
    }

    /// The pointer arriving is not enough on its own.
    @Test func arrivingDoesNotOpenImmediately() {
        var gate = HoverGate()
        gate.update(pointerIsInside: true, now: start)

        #expect(!gate.isOpen)
    }

    /// But it does mean the caller has to keep looking, because a pointer that
    /// stops moving sends nothing more.
    @Test func arrivingAsksToBeSampled() {
        var gate = HoverGate()
        gate.update(pointerIsInside: true, now: start)

        #expect(gate.wantsSampling)
    }

    @Test func stayingForTheDwellOpensIt() {
        var gate = HoverGate()
        _ = hold(&gate, inside: true, for: HoverGate.dwell, from: start)

        #expect(gate.isOpen)
    }

    /// The case that makes hover usable: crossing the top of the screen on the
    /// way somewhere else must leave the island alone.
    @Test func passingThroughNeverOpensIt() {
        var gate = HoverGate()
        var clock = hold(&gate, inside: true, for: HoverGate.dwell / 2, from: start)
        clock = hold(&gate, inside: false, for: 0.1, from: clock)

        #expect(!gate.isOpen)
        #expect(!gate.wantsSampling)

        // And the aborted dwell must not be credited to the next one.
        _ = hold(&gate, inside: true, for: HoverGate.dwell / 2, from: clock)
        #expect(!gate.isOpen)
    }
}

@Suite("HoverGate closing")
struct HoverGateClosingTests {

    @Test func leavingDoesNotCloseImmediately() {
        var gate = HoverGate()
        let clock = hold(&gate, inside: true, for: HoverGate.dwell, from: start)

        gate.update(pointerIsInside: false, now: clock)
        #expect(gate.isOpen)
    }

    @Test func stayingAwayForTheGraceClosesIt() {
        var gate = HoverGate()
        var clock = hold(&gate, inside: true, for: HoverGate.dwell, from: start)
        clock = hold(&gate, inside: false, for: HoverGate.grace, from: clock)

        #expect(!gate.isOpen)
        #expect(!gate.wantsSampling)
    }

    /// The pointer travelling from the pill onto the card below it leaves the
    /// island for a frame or two. That must not close anything.
    @Test func comingBackWithinTheGraceKeepsItOpen() {
        var gate = HoverGate()
        var clock = hold(&gate, inside: true, for: HoverGate.dwell, from: start)
        clock = hold(&gate, inside: false, for: HoverGate.grace / 2, from: clock)

        #expect(gate.isOpen)

        gate.update(pointerIsInside: true, now: clock)
        #expect(gate.isOpen)

        // Back to open, not back to the start of the dwell: one continuous hover.
        clock = hold(&gate, inside: false, for: HoverGate.grace / 2, from: clock)
        #expect(gate.isOpen)
    }

    /// An open island keeps asking to be sampled, because the pointer sitting on
    /// Kajo's own window produces events no global monitor can see.
    @Test func anOpenGateKeepsAskingToBeSampled() {
        var gate = HoverGate()
        _ = hold(&gate, inside: true, for: HoverGate.dwell, from: start)

        #expect(gate.wantsSampling)
    }
}

@Suite("Transient recovery hover")
struct TransientHoverTests {
    @Test func hiddenExternalSensorRequiresLongerDwell() {
        var gate = HoverGate()
        gate.update(pointerIsInside: true, now: start, dwell: 0.4)
        gate.update(pointerIsInside: true, now: start.addingTimeInterval(0.25), dwell: 0.4)
        #expect(!gate.isOpen)
        gate.update(pointerIsInside: true, now: start.addingTimeInterval(0.41), dwell: 0.4)
        #expect(gate.isOpen)
    }

    @Test func manualOpeningUsesLeaveGraceOnceArmed() {
        var gate = HoverGate()
        gate.open()
        #expect(gate.isOpen)
        gate.update(pointerIsInside: false, now: start)
        #expect(gate.isOpen)
        gate.update(pointerIsInside: false, now: start.addingTimeInterval(0.36))
        #expect(!gate.isOpen)
        gate.reset()
        #expect(!gate.wantsSampling)
    }
}
