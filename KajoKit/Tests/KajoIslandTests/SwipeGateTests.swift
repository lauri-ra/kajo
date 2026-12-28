import CoreGraphics
import KajoIsland
import Testing

@Suite("Swiping between activities")
struct SwipeGateTests {
    private static let page: CGFloat = 300

    /// One step each 10 ms, as a trackpad sends them.
    private func swipe(_ steps: [CGSize], pause: Double = 0) -> (gate: SwipeGate, end: Double) {
        var gate = SwipeGate()
        for (index, step) in steps.enumerated() { gate.move(by: step, at: Double(index) * 0.01) }
        return (gate, Double(steps.count - 1) * 0.01 + pause)
    }

    private func steps(_ width: CGFloat, _ count: Int) -> [CGSize] { Array(repeating: CGSize(width: width, height: 0.2), count: count) }

    @Test func theFingersSetTheDirectionAndTheDistance() {
        #expect(swipe(steps(-10, 5)).gate.direction == .next)
        #expect(swipe(steps(10, 5)).gate.direction == .previous)
        #expect(swipe(steps(-10, 5)).gate.travel == -30)
    }

    @Test func aSlowSwipeSwitchesOnlyNearHalfway() {
        let short = swipe(steps(-2, 95), pause: 0.2), long = swipe(steps(-2, 105), pause: 0.2)
        #expect(!short.gate.switches(over: Self.page, at: short.end))
        #expect(long.gate.switches(over: Self.page, at: long.end))
    }

    @Test func aQuickFlickSwitchesHoweverShort() {
        let flick = swipe(steps(16, 4))
        #expect(flick.gate.switches(over: Self.page, at: flick.end))
        // The same movement, but the fingers rested before they lifted.
        #expect(!flick.gate.switches(over: Self.page, at: flick.end + 0.2))
    }

    /// Fast enough to scroll, but not meant as a flick.
    @Test func anOrdinaryShortMovementReturns() {
        let drift = swipe(steps(-6, 10))
        #expect(!drift.gate.switches(over: Self.page, at: drift.end))
    }

    @Test func aFlickBackCancelsEvenPastThePoint() {
        let back = swipe(steps(-10, 32) + steps(10, 8))
        #expect(back.gate.travel < -Self.page * 0.4)
        #expect(!back.gate.switches(over: Self.page, at: back.end))
    }

    @Test func passingThePointIsReportedOnce() {
        var gate = SwipeGate(), reports = 0
        for (index, step) in (steps(-10, 25) + steps(10, 20) + steps(-10, 25)).enumerated() {
            gate.move(by: step, at: Double(index) * 0.01)
            if gate.passesPoint(over: Self.page) { reports += 1 }
        }
        #expect(reports == 1)
    }

    @Test func scrollingAListNeverSwitchesEvenWhenItDrifts() {
        let list = swipe([CGSize(width: 1, height: -8)] + Array(repeating: CGSize(width: -20, height: -2), count: 10))
        #expect(list.gate.axis == .vertical)
        #expect(list.gate.travel == 0)
        #expect(!list.gate.switches(over: Self.page, at: list.end))
    }

    @Test func theNextGestureStartsFresh() {
        var gate = swipe(steps(-50, 4)).gate
        gate.begin()
        #expect(gate == SwipeGate())
    }
}

@Suite("Pages during a swipe")
struct PageSwipeTests {
    private let music = CGSize(width: 300, height: 160), agents = CGSize(width: 380, height: 80)

    private func pages(_ travel: CGFloat, _ direction: SwipeGate.Direction = .next, hasNext: Bool = true) -> PageSwipe {
        PageSwipe(from: ActivityID(rawValue: "music"), size: music, to: hasNext ? (ActivityID(rawValue: "agents"), agents) : nil, direction: direction, travel: travel)
    }

    @Test func pagesMoveWithTheFingersAndNeverOverlap() {
        let start = pages(0), distance = start.distance
        #expect(distance > (music.width + agents.width) / 2)
        #expect(pages(-50).fromOffset == -50)
        #expect(pages(-50).toOffset == distance - 50)
        #expect(pages(50, .previous).toOffset == 50 - distance)
    }

    @Test func theIslandIsBetweenTheTwoSizes() {
        #expect(pages(0).size == music)
        #expect(pages(-pages(0).distance / 2).size == CGSize(width: 340, height: 120))
        #expect(pages(-5000).size == agents)
        #expect(pages(-5000).toOffset == 0)
    }

    @Test func lettingGoFinishesOrReturns() {
        for (direction, travel) in [(SwipeGate.Direction.next, CGFloat(-60)), (.previous, 60)] {
            let dragged = pages(travel, direction)
            #expect(dragged.finished(switching: true).toOffset == 0)
            #expect(dragged.finished(switching: true).size == agents)
            #expect(dragged.finished(switching: false).fromOffset == 0)
            #expect(dragged.finished(switching: false).toOffset == dragged.toOffset - travel)
        }
    }

    @Test func theLastPageGivesWayALittle() {
        let pulls = [-20, -100, -1000].map { pages($0, hasNext: false) }
        #expect(pulls.allSatisfy { $0.size == music && $0.fromOffset < 0 && $0.fromOffset > -36 })
        #expect(pulls[0].fromOffset > pulls[1].fromOffset && pulls[1].fromOffset > pulls[2].fromOffset)
        #expect(pulls[0].finished(switching: false).fromOffset == 0)
    }
}
