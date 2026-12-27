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
    compact: CompactLayout? = .belowNotch(width: 280, height: 24), height: CGFloat = 200, switcher: Bool = false,
    bubble: Bool = false
) -> IslandLayout {
    IslandLayout(on: screen, phase: phase, elapsed: elapsed, motion: motion, compact: compact,
                 expandedSize: CGSize(width: 380, height: height), showsSwitcher: switcher, maxExpandedWidth: 380,
                 hasBubble: bubble)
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

@Suite("Island layout with a second activity")
struct BubbleLayoutTests {
    private let content = CompactLayout.besideNotch(sideWidth: 44, pillWidth: 120)

    @Test func sitsRightOfTheFloatingPillAtTheSameHeight() {
        let shown = layout(.compact, on: external, compact: content, bubble: true)
        #expect(shown.bubbleCentre == CGPoint(x: 44 + 6 + 13, y: 13))
        #expect(shown.bubbleClickRegion == CGRect(x: 1280 + 34, y: 1440 - 2 - 26, width: 26, height: 26))
    }

    @Test func sitsMidwayDownTheHousing() {
        let shown = layout(.compact, on: macBook, compact: content, bubble: true)
        #expect(shown.bubbleCentre == CGPoint(x: 120.5 + 6 + 13, y: 16))
        #expect(shown.bubbleClickRegion == CGRect(x: 863.5 + 110.5, y: 1117 - 29, width: 26, height: 26))
    }

    @Test(arguments: [macBook, external])
    func onlyTheBubbleTakesClicksAndThePairIsNoWiderThanTheIslandAlone(screen: ScreenMetrics) throws {
        let alone = layout(.compact, on: screen, compact: content)
        let pair = layout(.compact, on: screen, compact: content, bubble: true)
        #expect(alone.bubbleClickRegion == nil)
        #expect(pair.clickRegion == nil)
        let before = try #require(alone.hoverBody), after = try #require(pair.hoverBody)
        let bubble = try #require(pair.bubbleClickRegion).offsetBy(dx: screen.frame.minX, dy: screen.frame.minY)
        #expect(after.minX == before.minX)
        #expect(bubble.maxX == before.maxX)
        #expect(bubble.minX - after.maxX == IslandLayout.bubbleGap)
        #expect(pair.stage == alone.stage)
    }

    @Test func aNarrowIslandNeverUncoversTheHousing() throws {
        let pair = layout(.compact, on: macBook, compact: .besideNotch(sideWidth: 20), bubble: true)
        let body = try #require(pair.hoverBody), housing = try #require(macBook.notchFrame)
        #expect(body.maxX >= housing.maxX && body.minX <= housing.minX)
    }

    /// Also at the very top of the screen, where the sensor reaches past a short pill.
    @Test(arguments: [macBook, external], [CGFloat(60), 120, 200])
    func pointingAtTheBubbleNeverOpensTheIsland(screen: ScreenMetrics, width: CGFloat) throws {
        let pair = layout(.compact, on: screen, compact: .besideNotch(sideWidth: 44, pillWidth: width), bubble: true)
        let bubble = try #require(pair.bubbleClickRegion).offsetBy(dx: screen.frame.minX, dy: screen.frame.minY)
        for x in [bubble.minX, bubble.midX, bubble.maxX] {
            for y in [bubble.minY, bubble.midY, screen.frame.maxY] {
                #expect(!pair.hoverRegions.contains { HoverRegion.contains(CGPoint(x: x, y: y), in: $0) })
            }
        }
        let body = try #require(pair.hoverBody)
        #expect(pair.hoverRegions.contains { HoverRegion.contains(CGPoint(x: body.midX, y: body.midY), in: $0) })
    }

    @Test(arguments: [macBook, external])
    func withoutOneItWaitsBehindTheIsland(screen: ScreenMetrics) {
        for phase in [IslandPresentation.Phase.absent, .entering, .compact, .peek, .expanded, .exiting] {
            let alone = layout(phase, on: screen, compact: content)
            #expect(alone.bubbleCentre.x + IslandLayout.bubbleSize / 2 <= alone.bodySize.width / 2)
            #expect(alone.bubbleCentre.x >= 0)
        }
    }

    @Test(arguments: [macBook, external])
    func theWidestPairFitsTheDrawingArea(screen: ScreenMetrics) {
        let pair = IslandLayout(on: screen, phase: .compact, elapsed: 0, motion: .standard,
                                compact: .besideNotch(sideWidth: 500, pillWidth: 500), expandedSize: .zero,
                                showsSwitcher: false, maxExpandedWidth: 0, hasBubble: true)
        #expect(pair.bubbleCentre.x + IslandLayout.bubbleSize / 2 <= pair.stage.width / 2)
    }

    private func neck(_ end: BubbleNeck.Circle, gap: CGFloat) -> BubbleNeck? {
        let bubble = CGPoint(x: end.centre.x + end.radius + gap + 13, y: end.centre.y)
        return BubbleNeck(from: end, to: BubbleNeck.Circle(centre: bubble, radius: 13))
    }

    @Test func theNeckThinsOutAndBreaksBeforeTheBubbleSettles() {
        let end = BubbleNeck.Circle(centre: CGPoint(x: 47, y: 13), radius: 13)
        let widths = [0, 1, 2, 3, 4].map { neck(end, gap: $0)?.thickness ?? 0 }
        #expect(widths.allSatisfy { $0 > 0 && $0 < IslandLayout.bubbleSize })
        #expect(widths == widths.sorted(by: >))
        #expect(neck(end, gap: IslandLayout.bubbleGap) == nil)
        // A spring moves a little too far before it rests.
        #expect(neck(end, gap: IslandLayout.bubbleGap + 1) == nil)
        #expect(neck(end, gap: -26) == nil)
    }

    /// The open island's corner is larger than the bubble and lower.
    @Test func theNeckTouchesBothCirclesWithoutCuttingIntoThem() throws {
        let corner = BubbleNeck.Circle(centre: CGPoint(x: 100, y: 28), radius: 28)
        let bubble = BubbleNeck.Circle(centre: CGPoint(x: 140, y: 13), radius: 13)
        let neck = try #require(BubbleNeck(from: corner, to: bubble))
        #expect(neck.above.centre.y < neck.below.centre.y)
        for arc in [neck.above, neck.below] {
            for circle in [corner, bubble] {
                let distance = hypot(arc.centre.x - circle.centre.x, arc.centre.y - circle.centre.y)
                #expect(abs(distance - arc.radius - circle.radius) < 1e-9)
            }
        }
    }
}
