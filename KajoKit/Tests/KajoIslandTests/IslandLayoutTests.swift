import CoreGraphics
import Foundation
import KajoIsland
import Testing

private let macBook = ScreenMetrics(
    frame: CGRect(x: 0, y: 0, width: 1728, height: 1117),
    visibleFrame: CGRect(x: 0, y: 0, width: 1728, height: 1084),
    auxiliaryTopLeftArea: CGRect(x: 0, y: 1085, width: 771, height: 32),
    auxiliaryTopRightArea: CGRect(x: 956, y: 1085, width: 772, height: 32),
    safeAreaTop: 32
)

/// Offset from the main display, so mixing up coordinate spaces shows.
private let external = ScreenMetrics(
    frame: CGRect(x: 1728, y: -300, width: 2560, height: 1440),
    visibleFrame: CGRect(x: 1728, y: -300, width: 2560, height: 1416)
)

private func layout(
    _ phase: IslandPresentation.Phase, on screen: ScreenMetrics, after elapsed: TimeInterval = 0,
    motion: IslandMotion = .standard,
    compact: CompactLayout? = .belowNotch(width: 280, height: 24), height: CGFloat = 200, fromEdge: Bool = false
) -> IslandLayout {
    IslandLayout(on: screen, phase: phase, elapsed: elapsed, motion: motion, compact: compact,
                 expandedSize: CGSize(width: 380, height: height), maxExpandedWidth: 380, growsFromEdge: fromEdge)
}

@Suite("Island layout with a notch")
struct NotchedLayoutTests {
    @Test func hiddenIslandWaitsBehindTheHousing() {
        let hidden = layout(.absent, on: macBook)
        #expect(!hidden.isVisible)
        #expect(hidden.bodySize == CGSize(width: 185, height: 0))
        #expect(hidden.clickRegion == nil)
        #expect(hidden.hoverRegions == [macBook.recoverySensor])
        #expect(!hidden.usesEdgeRecovery)
    }

    @Test func entranceGrowsAtOnceAndRevealsContentLater() {
        let delay = IslandMotion.standard.contentRevealDelay
        let early = layout(.entering, on: macBook)
        #expect(early.bodySize == CGSize(width: 280, height: 24))
        #expect(!early.isContentVisible)
        #expect(early.hoverBody == nil)
        let late = layout(.entering, on: macBook, after: delay)
        #expect(late.isContentVisible)
        #expect(late.hoverBody != nil)
        #expect(late.clickRegion == nil)
    }

    @Test func compactAndExpandedHangFromTheHousing() {
        for (phase, size) in [(IslandPresentation.Phase.compact, CGSize(width: 280, height: 24)),
                              (.expanded, CGSize(width: 380, height: 200))] {
            let shown = layout(phase, on: macBook)
            #expect(shown.bodySize == size)
            #expect(shown.topInset == 32)
            #expect(shown.offset == 0)
            #expect(shown.clickRegion == CGRect(x: 863.5 - size.width / 2, y: 1085 - size.height,
                                                width: size.width, height: size.height + 32))
        }
    }

    @Test func retreatShrinksBackAndReleasesClicks() {
        let leaving = layout(.exiting, on: macBook)
        #expect(leaving.isVisible)
        #expect(leaving.bodySize == CGSize(width: 185, height: 0))
        #expect(!leaving.isContentVisible)
        #expect(leaving.clickRegion == nil)
    }
}

@Suite("Island layout without a notch")
struct DetachedLayoutTests {
    @Test func hiddenIslandWaitsAtTheEdgeForTheLip() {
        let hidden = layout(.absent, on: external)
        #expect(hidden.isEdgeAttached)
        #expect(hidden.bodySize == CGSize(width: 180, height: 0))
        #expect(hidden.usesEdgeRecovery)
    }

    @Test func entranceStartsAsACircleThenWidens() {
        let circle = layout(.entering, on: external)
        #expect(circle.bodySize == CGSize(width: 36, height: 36))
        #expect(!circle.isEdgeAttached)
        let wide = layout(.entering, on: external, after: IslandMotion.standard.widenDelay)
        #expect(wide.bodySize == CGSize(width: 280, height: 36))
        #expect(!wide.isContentVisible)
    }

    @Test func compactCapsuleFloatsBelowTheMenuBar() {
        let shown = layout(.compact, on: external)
        #expect(shown.offset == 32)
        #expect(shown.topInset == 0)
        #expect(shown.clickRegion == CGRect(x: 1140, y: 1372, width: 280, height: 36))
        #expect(shown.hoverBody == CGRect(x: 2868, y: 1072, width: 280, height: 36))
        #expect(shown.hoverRegions.count == 3)
        #expect(!shown.usesEdgeRecovery)
    }

    @Test func retreatClosesToACircleThenLeavesTheScreen() {
        let closing = layout(.exiting, on: external)
        #expect(closing.bodySize == CGSize(width: 36, height: 36))
        #expect(closing.offset == 32)
        #expect(layout(.exiting, on: external, after: IslandMotion.standard.retreatTravelDelay).offset == -56)
    }

    @Test func theLipIsHoverableButNeverClickable() {
        let lip = layout(.lip, on: external, fromEdge: true)
        #expect(lip.isVisible)
        #expect(lip.bodySize == CGSize(width: 180, height: 8))
        #expect(lip.hoverBody == external.recoveryLipFrame)
        #expect(lip.clickRegion == nil)
        #expect(!lip.isContentVisible)
    }

    @Test func expandingFromTheLipStaysAttachedToTheEdge() {
        let open = layout(.expanded, on: external, fromEdge: true)
        #expect(open.isEdgeAttached)
        #expect(open.offset == 0)
        #expect(open.hoverBody?.maxY == external.frame.maxY)
        #expect(open.usesEdgeRecovery)
        let detached = layout(.expanded, on: external)
        #expect(!detached.isEdgeAttached)
        #expect(detached.offset == 32)
        let leaving = layout(.exiting, on: external, fromEdge: true)
        #expect(leaving.bodySize == CGSize(width: 180, height: 0))
        #expect(leaving.offset == 0)
    }
}

@Suite("Island layout on any display")
struct SharedLayoutTests {
    @Test(arguments: [macBook, external])
    func tallContentIsLimitedToTheScreen(screen: ScreenMetrics) {
        #expect(layout(.expanded, on: screen, height: 5_000).bodySize.height == screen.frame.height - 120)
    }

    @Test func compactContentChoosesItsSizeButNeverShrinksTheHousing() {
        let narrow = CompactLayout.belowNotch(width: 100, height: 30)
        #expect(layout(.compact, on: macBook, compact: narrow).bodySize == CGSize(width: 185, height: 30))
        #expect(layout(.compact, on: external, compact: narrow).bodySize == CGSize(width: 100, height: 36))
        #expect(layout(.compact, on: external, compact: narrow).compactFrame == CGSize(width: 100, height: 36))
        #expect(layout(.compact, on: macBook, compact: narrow).compactFrame == CGSize(width: 100, height: 30))
    }

    @Test(arguments: [macBook, external])
    func theStageNeverChangesSize(screen: ScreenMetrics) {
        let phases: [IslandPresentation.Phase] = [.absent, .entering, .compact, .lip, .expanded, .exiting]
        let stages = phases.map { layout($0, on: screen).stage }
        #expect(stages.allSatisfy { $0 == stages[0] && $0.width == 442 })
    }

    @Test(arguments: [macBook, external])
    func reducedMotionFadesInPlace(screen: ScreenMetrics) {
        let resting = layout(.compact, on: screen, motion: .reduced)
        let entering = layout(.entering, on: screen, motion: .reduced)
        #expect(entering.bodySize == resting.bodySize)
        #expect(entering.offset == resting.offset)
        #expect(entering.isContentVisible)
        let leaving = layout(.exiting, on: screen, after: 0.3, motion: .reduced)
        #expect(leaving.bodySize == resting.bodySize)
        #expect(leaving.offset == resting.offset)
        #expect(!leaving.isVisible)
        #expect(!layout(.absent, on: screen, motion: .reduced).isVisible)
    }
}
