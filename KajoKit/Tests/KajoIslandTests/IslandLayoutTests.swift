import CoreGraphics
import Foundation
import KajoIsland
import Testing

private let macBook = ScreenMetrics(
    frame: CGRect(x: 0, y: 0, width: 1728, height: 1117),
    auxiliaryTopLeftArea: CGRect(x: 0, y: 1085, width: 771, height: 32),
    auxiliaryTopRightArea: CGRect(x: 956, y: 1085, width: 772, height: 32),
    safeAreaTop: 32
)

/// Offset from the main display, so mixing up coordinate spaces shows.
private let external = ScreenMetrics(
    frame: CGRect(x: 1728, y: -300, width: 2560, height: 1440)
)

private func layout(
    _ phase: IslandPresentation.Phase, on screen: ScreenMetrics, after elapsed: TimeInterval = 0,
    motion: IslandMotion = .standard,
    compact: CompactLayout? = .belowNotch(width: 280, height: 24), height: CGFloat = 200, switcher: Bool = false
) -> IslandLayout {
    IslandLayout(on: screen, phase: phase, elapsed: elapsed, motion: motion, compact: compact,
                 expandedSize: CGSize(width: 380, height: height), showsSwitcher: switcher, maxExpandedWidth: 380)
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
struct FloatingLayoutTests {
    private let circle = CGSize(width: 26, height: 26)

    @Test func hiddenIslandWaitsAsACircleAboveTheScreen() {
        let hidden = layout(.absent, on: external)
        #expect(!hidden.isVisible)
        #expect(hidden.bodySize == circle)
        #expect(hidden.offset <= -circle.height - IslandLayout.shadowMargin)
        #expect(hidden.hoverRegions == [external.recoverySensor])
        #expect(hidden.usesEdgeRecovery)
    }

    @Test func entranceStartsAsACircleThenWidens() {
        let start = layout(.entering, on: external)
        #expect(start.bodySize == circle)
        #expect(start.offset == 2)
        let wide = layout(.entering, on: external, after: IslandMotion.standard.widenDelay)
        #expect(wide.bodySize == CGSize(width: 280, height: 26))
        #expect(!wide.isContentVisible)
    }

    @Test func thePillFloatsJustBelowTheEdge() {
        let shown = layout(.compact, on: external)
        #expect(!shown.hasHousing)
        #expect(shown.offset == 2)
        #expect(shown.topInset == 0)
        #expect(shown.clickRegion == CGRect(x: 1140, y: 1412, width: 280, height: 26))
        #expect(shown.hoverBody == CGRect(x: 2868, y: 1112, width: 280, height: 26))
        #expect(!shown.usesEdgeRecovery)
    }

    @Test func openingKeepsTheTopEdgeAndTheCentre() throws {
        let pill = layout(.compact, on: external), card = layout(.expanded, on: external)
        let before = try #require(pill.hoverBody), after = try #require(card.hoverBody)
        #expect(card.offset == pill.offset)
        #expect(after.maxY == before.maxY)
        #expect(after.midX == before.midX)
        #expect(after.size == CGSize(width: 380, height: 200))
    }

    /// Someone throwing the pointer at the top edge ends up in the gap.
    @Test func theGapAboveTheIslandCountsAsHoveringIt() throws {
        let card = layout(.expanded, on: external)
        let corner = CGPoint(x: try #require(card.hoverBody).minX, y: external.frame.maxY)
        #expect(card.hoverRegions.contains { HoverRegion.contains(corner, in: $0) })
        #expect(card.hoverRegions.allSatisfy { external.frame.contains($0) })
    }

    @Test func retreatClosesToACircleThenLeavesTheScreen() {
        let closing = layout(.exiting, on: external)
        #expect(closing.bodySize == circle)
        #expect(closing.offset == 2)
        #expect(layout(.exiting, on: external, after: IslandMotion.standard.retreatTravelDelay).offset
            == layout(.absent, on: external).offset)
    }

    @Test func thePeekIsHoverableButNeverClickable() {
        let peek = layout(.peek, on: external)
        #expect(peek.isVisible)
        #expect(peek.bodySize == CGSize(width: 72, height: 26))
        #expect(peek.hoverBody == external.peekFrame)
        #expect(peek.clickRegion == nil)
        #expect(!peek.isContentVisible)
        #expect(peek.usesEdgeRecovery)
        #expect(!layout(.expanded, on: external).usesEdgeRecovery)
    }
}

@Suite("Island layout beside the notch")
struct BesideNotchLayoutTests {
    private let sides = CompactLayout.besideNotch(sideWidth: 48)

    @Test func wrapsTheHousingWithoutReachingBelowIt() {
        let shown = layout(.compact, on: macBook, compact: sides)
        #expect(shown.bodySize == CGSize(width: 281, height: 0))
        #expect(shown.topInset == 32)
        #expect(shown.housingWidth == 185)
        #expect(shown.hoverBody == CGRect(x: 863.5 - 140.5, y: 1085, width: 281, height: 32))
        #expect(IslandLayout.compactFrame(of: sides, on: macBook) == CGRect(x: 0, y: 0, width: 281, height: 32))
    }

    @Test func closesUpWithoutANotch() {
        let shown = layout(.compact, on: external, compact: sides)
        #expect(shown.offset == 2)
        #expect(shown.bodySize == CGSize(width: 96, height: 26))
        #expect(IslandLayout.compactFrame(of: sides, on: external) == CGRect(x: 0, y: 0, width: 96, height: 26))
        // Already visible, so hovering opens it at once.
        #expect(!shown.usesEdgeRecovery)
    }

    @Test func contentMayAskForAnotherWidthWithoutANotch() {
        let wide = CompactLayout.besideNotch(sideWidth: 48, pillWidth: 150)
        #expect(layout(.compact, on: external, compact: wide).bodySize.width == 150)
        #expect(layout(.compact, on: macBook, compact: wide).bodySize.width == 281)
    }

    @Test(arguments: [macBook, external])
    func letsClicksThroughButStillReactsToThePointer(screen: ScreenMetrics) {
        let shown = layout(.compact, on: screen, compact: sides)
        #expect(shown.isContentVisible)
        #expect(shown.clickRegion == nil)
        #expect(shown.hoverBody != nil)
        #expect(layout(.expanded, on: screen, compact: nil).clickRegion != nil)
    }

    @Test(arguments: [macBook, external])
    func leavesInTheHiddenPose(screen: ScreenMetrics) {
        #expect(layout(.exiting, on: screen, compact: sides).bodySize == layout(.absent, on: screen, compact: nil).bodySize)
    }

    @Test func noActivityCanTakeOverTheMenuBar() {
        let greedy = layout(.compact, on: macBook, compact: .besideNotch(sideWidth: 500))
        #expect(greedy.bodySize.width == 185 + 2 * IslandLayout.maxSideWidth)
        #expect(greedy.bodySize.width <= greedy.stage.width)
        let pill = layout(.compact, on: external, compact: .besideNotch(sideWidth: 48, pillWidth: 500))
        #expect(pill.bodySize.width == IslandLayout.maxPillWidth)
    }
}

@Suite("Island layout on any display")
struct SharedLayoutTests {
    @Test(arguments: [macBook, external])
    func tallContentIsLimitedToTheScreen(screen: ScreenMetrics) {
        #expect(layout(.expanded, on: screen, height: 5_000).bodySize.height == screen.frame.height - 120)
    }

    @Test(arguments: [macBook, external])
    func theSwitcherAddsRoomBelowWithoutMovingTheTop(screen: ScreenMetrics) {
        let alone = layout(.expanded, on: screen), switching = layout(.expanded, on: screen, switcher: true)
        #expect(switching.bodySize.height == alone.bodySize.height + IslandLayout.switcherHeight)
        #expect(switching.offset == alone.offset)
        #expect(switching.hoverBody?.maxY == alone.hoverBody?.maxY)
        #expect(layout(.expanded, on: screen, height: 5_000, switcher: true).bodySize.height == screen.frame.height - 120)
        #expect(layout(.compact, on: screen, switcher: true).bodySize == layout(.compact, on: screen).bodySize)
    }

    @Test func compactContentChoosesItsSizeButNeverShrinksTheHousing() {
        let narrow = CompactLayout.belowNotch(width: 100, height: 30)
        #expect(layout(.compact, on: macBook, compact: narrow).bodySize == CGSize(width: 185, height: 30))
        #expect(layout(.compact, on: external, compact: narrow).bodySize == CGSize(width: 100, height: 30))
        #expect(IslandLayout.compactFrame(of: narrow, on: external) == CGRect(x: 0, y: 0, width: 100, height: 30))
        #expect(IslandLayout.compactFrame(of: narrow, on: macBook) == CGRect(x: 0, y: 32, width: 100, height: 30))
    }

    @Test(arguments: [macBook, external])
    func theStageNeverChangesSize(screen: ScreenMetrics) {
        let phases: [IslandPresentation.Phase] = [.absent, .entering, .compact, .peek, .expanded, .exiting]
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
