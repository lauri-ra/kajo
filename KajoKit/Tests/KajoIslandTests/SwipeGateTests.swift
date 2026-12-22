import CoreGraphics
import KajoIsland
import Testing

@Suite("Swiping between activities")
struct SwipeGateTests {
    private func swipe(_ steps: [CGSize]) -> (fired: [SwipeGate.Direction], axis: SwipeGate.Axis) {
        var gate = SwipeGate()
        gate.begin()
        return (steps.compactMap { gate.move(by: $0) }, gate.axis)
    }

    @Test func fingersMovingLeftBringInTheNextActivity() {
        #expect(swipe(Array(repeating: CGSize(width: -10, height: 1), count: 5)).fired == [.next])
        #expect(swipe(Array(repeating: CGSize(width: 10, height: 1), count: 5)).fired == [.previous])
    }

    @Test func aLongSwipeSwitchesOnlyOnce() {
        #expect(swipe(Array(repeating: CGSize(width: -30, height: 0), count: 20)).fired == [.next])
    }

    @Test func aShortNudgeDoesNothing() {
        let nudge = swipe([CGSize(width: -20, height: 0)])
        #expect(nudge.fired.isEmpty)
        #expect(nudge.axis == .sideways)
    }

    @Test func scrollingAListNeverSwitchesEvenWhenItDrifts() {
        let drifting = [CGSize(width: 1, height: -8)] + Array(repeating: CGSize(width: -20, height: -2), count: 10)
        let result = swipe(drifting)
        #expect(result.fired.isEmpty)
        #expect(result.axis == .vertical)
    }

    @Test func theNextGestureStartsFresh() {
        var gate = SwipeGate()
        #expect(gate.move(by: CGSize(width: -50, height: 0)) == .next)
        gate.begin()
        #expect(gate.axis == .undecided)
        #expect(gate.move(by: CGSize(width: 50, height: 0)) == .previous)
    }
}
