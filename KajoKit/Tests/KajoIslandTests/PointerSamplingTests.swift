import CoreGraphics
import Foundation
import KajoIsland
import Testing

@Suite struct PointerSamplingTests {
    private let screen = CGRect(x: 0, y: 0, width: 1000, height: 800)
    private let visible = CGRect(x: 0, y: 70, width: 1000, height: 700)
    private func at(_ seconds: TimeInterval) -> Date { Date(timeIntervalSinceReferenceDate: seconds) }

    private func interval(_ point: CGPoint, deciding: Bool = false, busy: Bool = false, after: TimeInterval) -> TimeInterval? {
        var sampling = PointerSampling()
        sampling.pointerSeen(at: point, now: at(0))
        sampling.pointerSeen(at: point, now: at(after))
        return sampling.interval(isDeciding: deciding, isBusy: busy, screen: screen, visible: visible, now: at(after))
    }

    private let middle = CGPoint(x: 500, y: 400)

    @Test func aRestingPointerAwayFromTheIslandCostsNothing() {
        #expect(interval(middle, after: 1) == PointerSampling.watching)
        #expect(interval(middle, after: 3) == nil)
    }

    @Test(arguments: [CGPoint(x: 500, y: 799), CGPoint(x: 500, y: 700), CGPoint(x: 500, y: 20)])
    func keepsLookingWhereMovementIsNotReported(point: CGPoint) {
        #expect(interval(point, after: 60) == PointerSampling.watching)
    }

    @Test func anOpenIslandOrARunningDelayIsAlwaysWatched() {
        #expect(interval(middle, busy: true, after: 60) == PointerSampling.watching)
        #expect(interval(middle, deciding: true, after: 60) == PointerSampling.deciding)
    }

    @Test func movingStartsItAgain() {
        var sampling = PointerSampling()
        sampling.pointerSeen(at: middle, now: at(0))
        sampling.pointerSeen(at: CGPoint(x: 501, y: 400), now: at(60))
        #expect(sampling.interval(isDeciding: false, isBusy: false, screen: screen, visible: visible, now: at(61))
            == PointerSampling.watching)
    }

    @Test func anUnknownScreenIsWatched() {
        var sampling = PointerSampling()
        sampling.pointerSeen(at: middle, now: at(0))
        #expect(sampling.interval(isDeciding: false, isBusy: false, screen: nil, visible: nil, now: at(60))
            == PointerSampling.watching)
    }
}
