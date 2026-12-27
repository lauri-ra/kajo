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
    auxiliaryTopLeftArea: CGRect(x: 0, y: 1085, width: 771, height: 32),
    auxiliaryTopRightArea: CGRect(x: 956, y: 1085, width: 772, height: 32),
    safeAreaTop: 32
)

/// What a screen without a camera housing reports. No external display exists on
/// the development machine, so this stands in for one and is the only way the
/// pill fallback gets exercised at all.
private let externalDisplay = ScreenMetrics(
    frame: CGRect(x: 1728, y: 0, width: 2560, height: 1440)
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
            frame: CGRect(x: -2560, y: -300, width: 2560, height: 1440)
        )

        #expect(!toTheLeft.hasNotch)
    }

    /// A housing needs both strips to bound it. One alone says where an edge is
    /// but not where the gap ends.
    @Test func oneStripAloneIsNotAHousing() {
        let halfReported = ScreenMetrics(
            frame: sixteenInch.frame,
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
            auxiliaryTopLeftArea: sixteenInch.auxiliaryTopLeftArea,
            auxiliaryTopRightArea: sixteenInch.auxiliaryTopRightArea,
            safeAreaTop: 0
        )

        #expect(noInset.notchFrame == nil)
    }
}

@Suite("ScreenMetrics island")
struct ScreenMetricsIslandTests {

    /// The island starts at the screen's top edge and contains the housing's
    /// cutout, so the two read as one shape.
    @Test func theIslandStartsAtTheTopEdgeAndSwallowsTheHousing() {
        let island = sixteenInch.islandFrame(width: 185, height: 14)

        #expect(island == CGRect(x: 771, y: 1071, width: 185, height: 46))
        #expect(island.maxY == sixteenInch.frame.maxY)
    }

    /// Without a housing it floats just below the edge, centred on its own screen
    /// even when that has a negative origin.
    @Test func withoutAHousingItFloatsBelowTheEdge() {
        let toTheLeft = ScreenMetrics(frame: CGRect(x: -2560, y: -300, width: 2560, height: 1440))

        #expect(toTheLeft.islandFrame(width: 100, height: 24) == CGRect(x: -1330, y: 1114, width: 100, height: 24))
    }

    /// If growing moved either, the island would appear to jump the moment it
    /// had something to say.
    @Test(arguments: [sixteenInch, externalDisplay])
    func growingKeepsTheCentreAndTheTopEdge(screen: ScreenMetrics) {
        let small = screen.islandFrame(width: 190, height: 14), large = screen.islandFrame(width: 380, height: 250)

        #expect(large.midX == small.midX)
        #expect(large.maxY == small.maxY)
        #expect(large.minY < small.minY)
    }
}

@Suite("Recovery at the top edge")
struct RecoveryTests {
    @Test func pointerAtExactPhysicalTopEdgeCanRecoverTheIsland() {
        for screen in [externalDisplay, sixteenInch] {
            let point = CGPoint(x: screen.recoverySensor.midX, y: screen.frame.maxY)
            #expect(HoverRegion.contains(point, in: screen.recoverySensor))
        }
        #expect(sixteenInch.recoverySensor == sixteenInch.notchFrame)
    }

    @Test func topEdgeDwellRevealsThePeekAndThenOpensOnAnOffsetDisplay() {
        let screen = ScreenMetrics(frame: CGRect(x: -2000, y: -500, width: 2000, height: 1200))
        let point = CGPoint(x: screen.frame.midX, y: screen.frame.maxY)
        let now = Date(timeIntervalSince1970: 10_000)
        var gate = EdgeHoverGate()
        for (index, elapsed) in [0.0, 0.25, 0.401].enumerated() {
            gate.update(pointerInSensor: HoverRegion.contains(point, in: screen.recoverySensor),
                        pointerOnPeek: HoverRegion.contains(point, in: screen.peekFrame),
                        pointerInExpandedRegion: false, now: now.addingTimeInterval(elapsed))
            #expect(gate.stage == [.hidden, .peek, .expanded][index])
        }
    }

    /// Moving from the edge down onto the small pill must not cross a gap.
    @Test func theSensorReachesThePeek() {
        #expect(externalDisplay.recoverySensor.intersects(externalDisplay.peekFrame))
        #expect(externalDisplay.recoverySensor.maxY == externalDisplay.frame.maxY)
    }

    @Test func hoverBoundaryDoesNotExtendIntoAnotherScreenOrEmptyRegion() {
        let sensor = externalDisplay.recoverySensor
        #expect(!HoverRegion.contains(CGPoint(x: sensor.midX, y: sensor.maxY + 0.1), in: sensor))
        #expect(!HoverRegion.contains(CGPoint(x: sensor.maxX + 0.1, y: sensor.midY), in: sensor))
        #expect(!HoverRegion.contains(.zero, in: .zero))
    }
}
