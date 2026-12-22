import CoreGraphics
import Foundation
import Testing

import KajoIsland

// MARK: - Fixtures

/// The machine this was developed on, measured rather than looked up: a 16"
/// MacBook Pro at its default scaled resolution. Every number here came off a
/// live `NSScreen`, so a failure against it means the derivation changed, not
/// that the hardware did.
private let sixteenInch = ScreenMetrics(
    frame: CGRect(x: 0, y: 0, width: 1728, height: 1117),
    visibleFrame: CGRect(x: 0, y: 0, width: 1728, height: 1084),
    auxiliaryTopLeftArea: CGRect(x: 0, y: 1085, width: 771, height: 32),
    auxiliaryTopRightArea: CGRect(x: 956, y: 1085, width: 772, height: 32),
    safeAreaTop: 32
)

/// What a screen without a camera housing reports. No external display exists on
/// the development machine, so this stands in for one and is the only way the
/// pill fallback gets exercised at all.
private let externalDisplay = ScreenMetrics(
    frame: CGRect(x: 1728, y: 0, width: 2560, height: 1440),
    visibleFrame: CGRect(x: 1728, y: 0, width: 2560, height: 1415)
)

@Suite("ScreenMetrics notch geometry")
struct ScreenMetricsNotchTests {

    /// The measured numbers, pinned. Width is the gap between the menu-bar
    /// strips and height is the safe area, so both derivations are covered.
    @Test func theNotchMatchesTheMeasuredHardware() {
        #expect(sixteenInch.notchFrame == CGRect(x: 771, y: 1085, width: 185, height: 32))
    }

    /// The housing sits half a point left of the screen's midpoint. Anything
    /// that centred the island would be wrong by that much on every frame.
    @Test func theNotchIsNotCentred() throws {
        let notch = try #require(sixteenInch.notchFrame)

        #expect(notch.midX != sixteenInch.frame.midX)
        #expect(notch.midX == 863.5)
    }

    /// The status bar is 22 points and the housing is 32. Using the former would
    /// leave the island floating inside the cutout.
    @Test func theNotchIsTallerThanTheMenuBar() throws {
        let notch = try #require(sixteenInch.notchFrame)

        #expect(notch.height == sixteenInch.safeAreaTop)
        #expect(notch.minY > sixteenInch.visibleFrame.maxY)
    }

    @Test func aScreenWithAHousingSaysSo() {
        #expect(sixteenInch.hasNotch)
    }
}

@Suite("ScreenMetrics without a notch")
struct ScreenMetricsFallbackTests {

    /// The case that cannot be tested on this machine for real, and the one the
    /// pill fallback exists for.
    @Test func anExternalDisplayHasNoNotch() {
        #expect(externalDisplay.notchFrame == nil)
        #expect(!externalDisplay.hasNotch)
    }

    /// A second display starts wherever the main one ends, and can start at a
    /// negative coordinate. Deriving from the screen's own edges rather than
    /// from zero is what keeps that working.
    @Test func aDisplayLeftOfTheMainOneIsHandled() {
        let toTheLeft = ScreenMetrics(
            frame: CGRect(x: -2560, y: -300, width: 2560, height: 1440),
            visibleFrame: CGRect(x: -2560, y: -300, width: 2560, height: 1415)
        )

        #expect(!toTheLeft.hasNotch)
    }

    /// A housing needs both strips to bound it. One alone says where an edge is
    /// but not where the gap ends.
    @Test func oneStripAloneIsNotAHousing() {
        let halfReported = ScreenMetrics(
            frame: sixteenInch.frame,
            visibleFrame: sixteenInch.visibleFrame,
            auxiliaryTopLeftArea: sixteenInch.auxiliaryTopLeftArea,
            safeAreaTop: 32
        )

        #expect(halfReported.notchFrame == nil)
    }

    /// Strips that meet leave nothing to draw into, so this is a screen without
    /// a housing however the fields are filled in.
    @Test func stripsThatTouchLeaveNoNotch() {
        let noGap = ScreenMetrics(
            frame: sixteenInch.frame,
            visibleFrame: sixteenInch.visibleFrame,
            auxiliaryTopLeftArea: CGRect(x: 0, y: 1085, width: 864, height: 32),
            auxiliaryTopRightArea: CGRect(x: 864, y: 1085, width: 864, height: 32),
            safeAreaTop: 32
        )

        #expect(noGap.notchFrame == nil)
    }

    /// Strips with no safe area behind them describe a menu bar, not a housing.
    @Test func stripsWithoutASafeAreaAreNotAHousing() {
        let noInset = ScreenMetrics(
            frame: sixteenInch.frame,
            visibleFrame: sixteenInch.visibleFrame,
            auxiliaryTopLeftArea: sixteenInch.auxiliaryTopLeftArea,
            auxiliaryTopRightArea: sixteenInch.auxiliaryTopRightArea,
            safeAreaTop: 0
        )

        #expect(noInset.notchFrame == nil)
    }
}

@Suite("ScreenMetrics resting island")
struct ScreenMetricsRestingIslandTests {

    /// The island starts at the screen's top edge and contains the housing's
    /// cutout, so the two read as one shape. Only the part below the housing is
    /// ever visible, which is what `drop` measures.
    @Test func theIslandStartsAtTheTopEdgeAndSwallowsTheHousing() throws {
        let notch = try #require(sixteenInch.notchFrame)
        let island = sixteenInch.restingIslandFrame(drop: 14)

        #expect(island.maxY == sixteenInch.frame.maxY)
        #expect(island.minY == notch.minY - 14)
        #expect(island == CGRect(x: 771, y: 1071, width: 185, height: 46))
    }

    /// Matching the housing's width is what makes the two read as one shape.
    @Test func theIslandIsAsWideAsTheHousing() throws {
        let notch = try #require(sixteenInch.notchFrame)

        #expect(sixteenInch.restingIslandFrame(drop: 14).width == notch.width)
    }

    /// The housing is half a point off centre, and the island inherits that
    /// rather than correcting it — a corrected island would sit visibly beside
    /// the thing it is pretending to be part of.
    @Test func theIslandInheritsTheHousingsOffCentreness() {
        let island = sixteenInch.restingIslandFrame(drop: 14)

        #expect(island.midX == 863.5)
        #expect(island.midX != sixteenInch.frame.midX)
    }

    /// The fallback. With no housing to hang from, the menu bar's lower edge is
    /// the closest equivalent, and the screen's own centre is the only anchor.
    @Test func withoutAHousingItHangsFromTheMenuBarAndIsCentred() {
        let island = externalDisplay.restingIslandFrame(drop: 14)

        #expect(island.maxY == externalDisplay.visibleFrame.maxY)
        #expect(island.midX == externalDisplay.frame.midX)
        #expect(island.width == ScreenMetrics.housinglessIslandWidth)
        #expect(island.height == 14)
    }

    /// The island grows sideways from its own centre. If it did not, the pill
    /// would appear to jump left or right the moment it had something to say.
    @Test func aWiderIslandKeepsTheSameCentreAndTopEdge() {
        let resting = sixteenInch.restingIslandFrame(drop: 14)
        let wider = sixteenInch.islandFrame(width: 280, drop: 24)

        #expect(wider.midX == resting.midX)
        #expect(wider.maxY == resting.maxY)
        #expect(wider.width == 280)
        #expect(wider.minY < resting.minY)
    }

    /// The same on a screen with no housing, where the anchor comes from the
    /// menu bar and the screen's centre instead.
    @Test func aWiderIslandOnAPlainScreenStaysAnchoredToo() {
        let resting = externalDisplay.restingIslandFrame(drop: 14)
        let wider = externalDisplay.islandFrame(width: 280, drop: 24)

        #expect(wider.midX == resting.midX)
        #expect(wider.maxY == resting.maxY)
    }

    /// A display at a negative origin gets its own edges, not the global ones.
    @Test func theFallbackFollowsTheScreenItIsOn() {
        let toTheLeft = ScreenMetrics(
            frame: CGRect(x: -2560, y: -300, width: 2560, height: 1440),
            visibleFrame: CGRect(x: -2560, y: -300, width: 2560, height: 1415)
        )
        let island = toTheLeft.restingIslandFrame(drop: 14)

        #expect(island.midX == -1280)
        #expect(island.maxY == 1115)
    }
}

@Suite("Transient island geometry")
struct TransientIslandGeometryTests {
    @Test func pointerAtExactPhysicalTopEdgeCanRecoverTheIsland() {
        for screen in [externalDisplay, sixteenInch] {
            let point = CGPoint(x: screen.recoverySensor.midX, y: screen.frame.maxY)
            #expect(HoverRegion.contains(point, in: screen.recoverySensor))
        }
    }

    @Test func topEdgeDwellRevealsLipAndQueueOnOffsetDisplay() {
        let screen = ScreenMetrics(frame: CGRect(x: -2000, y: -500, width: 2000, height: 1200),
                                   visibleFrame: CGRect(x: -2000, y: -500, width: 2000, height: 1176))
        let point = CGPoint(x: screen.frame.midX, y: screen.frame.maxY)
        let now = Date(timeIntervalSince1970: 10_000)
        var gate = EdgeHoverGate()
        for (index, elapsed) in [0.0, 0.25, 0.401].enumerated() {
            gate.update(pointerInSensor: HoverRegion.contains(point, in: screen.recoverySensor),
                        pointerOnLip: HoverRegion.contains(point, in: screen.recoveryLipFrame),
                        pointerInExpandedRegion: false, now: now.addingTimeInterval(elapsed))
            #expect(gate.stage == [.hidden, .lip, .expanded][index])
        }
    }

    @Test func hoverBoundaryDoesNotExtendIntoAnotherScreenOrEmptyRegion() {
        let sensor = externalDisplay.recoverySensor
        #expect(!HoverRegion.contains(CGPoint(x: sensor.midX, y: sensor.maxY + 0.1), in: sensor))
        #expect(!HoverRegion.contains(CGPoint(x: sensor.maxX + 0.1, y: sensor.midY), in: sensor))
        #expect(!HoverRegion.contains(.zero, in: .zero))
    }

    @Test func recoveryLipIsOneThirdOfMenuBarAndQueueGrowsFromSameEdge() {
        let screen = ScreenMetrics(frame: CGRect(x: -2000, y: -500, width: 2000, height: 1200),
                                   visibleFrame: CGRect(x: -2000, y: -500, width: 2000, height: 1176))
        let lip = screen.recoveryLipFrame
        #expect(lip == CGRect(x: -1090, y: 692, width: 180, height: 8))
        #expect(lip.contains(CGPoint(x: screen.frame.midX, y: screen.frame.maxY - 1)))
        let queue = screen.edgeAttachedFrame(width: 380, height: 250)
        #expect(queue.maxY == lip.maxY)
        #expect(queue.midX == lip.midX)
        #expect(queue.minY < lip.minY)
    }

    @Test func recoveryLipRetainsDepthWithAutoHiddenMenuBar() {
        let screen = ScreenMetrics(frame: externalDisplay.frame, visibleFrame: externalDisplay.frame)
        #expect(screen.recoveryLipFrame.height == 8)
        #expect(screen.recoveryLipFrame.maxY == screen.frame.maxY)
    }

    @Test func externalCapsuleHasSeparateEdgeAndMenuBarAnchors() {
        let body = externalDisplay.transientBodyFrame(width: 280, height: 36)
        #expect(body.maxY == externalDisplay.visibleFrame.maxY - 8)
        #expect(body.midX == externalDisplay.frame.midX)
        #expect(externalDisplay.recoverySensor.maxY == externalDisplay.frame.maxY)
        #expect(externalDisplay.recoverySensor.size == CGSize(width: 180, height: 6))
        let expanded = externalDisplay.transientBodyFrame(width: 380, height: 250)
        #expect(expanded.maxY == body.maxY)
        #expect(expanded.midX == body.midX)
        let corridor = externalDisplay.hoverCorridor(to: expanded)
        #expect(corridor.minY == expanded.maxY)
        #expect(corridor.maxY == externalDisplay.recoverySensor.minY)
    }

    @Test func hiddenMenuBarAndNegativeOriginsUsePhysicalEdge() {
        let screen = ScreenMetrics(frame: CGRect(x: -2000, y: -500, width: 2000, height: 1200),
                                   visibleFrame: CGRect(x: -2000, y: -500, width: 2000, height: 1200))
        let body = screen.transientBodyFrame(width: 280, height: 36)
        #expect(body.maxY == 692)
        #expect(body.midX == -1000)
        #expect(screen.recoverySensor.maxY == 700)
    }

    @Test func notchedBodyAndRecoveryFollowMeasuredHousing() {
        let body = sixteenInch.transientBodyFrame(width: 280, height: 24)
        #expect(body.midX == sixteenInch.notchFrame?.midX)
        #expect(body.maxY == sixteenInch.frame.maxY)
        #expect(body.minY == sixteenInch.notchFrame!.minY - 24)
        #expect(sixteenInch.recoverySensor == sixteenInch.notchFrame)
    }
}
