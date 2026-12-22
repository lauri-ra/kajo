import CoreGraphics
import Foundation

/// The measurements of one screen that decide where the island can be drawn.
///
/// This is a plain value so the geometry can be tested with no screen attached
/// and no window on screen; the app target holds the only code that reads
/// `NSScreen`, and all it does is fill this in. Every rect is in AppKit's global
/// space, whose origin is the bottom-left of the main screen, so a second display
/// can sit at a negative origin and nothing here may assume otherwise. The
/// numbers are points and they change with resolution or scaling, so a stored
/// copy has to be rebuilt when the screen configuration does.
public struct ScreenMetrics: Hashable, Sendable {

    /// The whole screen, menu bar and camera housing included.
    public let frame: CGRect

    /// What is left once the menu bar and the Dock are taken out. It stops a
    /// point short of the housing's bottom edge on this hardware, so it cannot
    /// be used to derive the notch.
    public let visibleFrame: CGRect

    /// The usable strip of menu bar left of the camera housing. Absent on a
    /// screen that has no housing.
    public let auxiliaryTopLeftArea: CGRect?

    /// The usable strip right of the camera housing.
    public let auxiliaryTopRightArea: CGRect?

    /// How far down from the top edge the camera housing reaches. Deeper than
    /// the menu bar is tall, which is why the status bar's own thickness is the
    /// wrong number to build the island from.
    public let safeAreaTop: CGFloat

    public init(
        frame: CGRect,
        visibleFrame: CGRect,
        auxiliaryTopLeftArea: CGRect? = nil,
        auxiliaryTopRightArea: CGRect? = nil,
        safeAreaTop: CGFloat = 0
    ) {
        self.frame = frame
        self.visibleFrame = visibleFrame
        self.auxiliaryTopLeftArea = auxiliaryTopLeftArea
        self.auxiliaryTopRightArea = auxiliaryTopRightArea
        self.safeAreaTop = safeAreaTop
    }
}

// MARK: - Where the island goes

extension ScreenMetrics {

    /// Deliberately observes dwell only. Never use this as a click region.
    public var recoverySensor: CGRect {
        notchFrame ?? CGRect(x: frame.midX - 90, y: frame.maxY - 6, width: 180, height: 6)
    }

    /// A shallow, temporary edge lip. When the menu bar is hidden, retain the
    /// usual 8 pt depth rather than shrinking the hover target to nothing.
    public var recoveryLipFrame: CGRect {
        edgeAttachedFrame(width: Self.housinglessIslandWidth, height: menuBarHeight / 3)
    }

    /// Falls back to the usual height while the menu bar is hidden.
    public var menuBarHeight: CGFloat {
        let visible = frame.maxY - visibleFrame.maxY
        return visible > 0 ? visible : 24
    }

    public func edgeAttachedFrame(width: CGFloat, height: CGFloat) -> CGRect {
        CGRect(x: frame.midX - width / 2, y: frame.maxY - height, width: width, height: height)
    }

    /// External bodies settle below the visible menu bar, while their animation
    /// starts at the physical edge. An auto-hidden menu bar leaves an 8 pt gap.
    public func transientBodyFrame(width: CGFloat, height: CGFloat) -> CGRect {
        if hasNotch { return islandFrame(width: width, drop: height) }
        return CGRect(x: frame.midX - width / 2, y: visibleFrame.maxY - 8 - height,
                      width: width, height: height)
    }

    public func hoverCorridor(to body: CGRect) -> CGRect {
        CGRect(x: recoverySensor.minX, y: body.maxY,
               width: recoverySensor.width, height: max(0, recoverySensor.minY - body.maxY))
    }

    /// The camera housing, or nil on a screen without one.
    ///
    /// Horizontally it is the gap the two menu-bar strips leave between them,
    /// because the housing is not quite centred — half a point off on a 16" — and
    /// centring the island would sit it visibly wrong. Vertically it comes from
    /// the safe area, which is the only thing that reports the housing's depth.
    public var notchFrame: CGRect? {
        guard safeAreaTop > 0,
              let left = auxiliaryTopLeftArea,
              let right = auxiliaryTopRightArea
        else { return nil }

        let width = right.minX - left.maxX
        guard width > 0 else { return nil }

        return CGRect(
            x: left.maxX,
            y: frame.maxY - safeAreaTop,
            width: width,
            height: safeAreaTop
        )
    }

    /// Whether there is a housing to hide the resting island behind. False means
    /// the island has to draw as a pill below the menu bar instead.
    public var hasNotch: Bool { notchFrame != nil }
}

// MARK: - The resting island

extension ScreenMetrics {

    /// How wide the island rests when there is no camera housing to match.
    public static let housinglessIslandWidth: CGFloat = 180

    /// Where the resting island draws, reaching `drop` points below the housing.
    public func restingIslandFrame(drop: CGFloat) -> CGRect {
        islandFrame(width: notchFrame?.width ?? Self.housinglessIslandWidth, drop: drop)
    }

    /// The island at a chosen width, starting at the screen's very top edge and
    /// reaching `drop` points below the camera housing.
    ///
    /// The rect deliberately contains the housing's cutout. Nothing drawn inside
    /// it is visible — it is a hole with no display behind it — but the pixels
    /// either side of it are, and they are where the menu bar draws. So an island
    /// that starts at the top edge appears to swallow the housing and read as one
    /// continuous shape, while one that started at the housing's lower edge can
    /// only ever look like a separate bar floating underneath it.
    ///
    /// The cost is deliberate: while the island is wider than the housing it
    /// covers a strip of menu bar either side, and anything under that strip
    /// cannot be clicked.
    ///
    /// A screen with no housing has nothing to swallow, so there the island hangs
    /// from the bottom of the menu bar and `drop` is its whole height.
    ///
    /// Growing only ever moves the two side edges outwards: the centre comes from
    /// the housing, so a wider island never appears to slide sideways.
    public func islandFrame(width: CGFloat, drop: CGFloat) -> CGRect {
        guard let notch = notchFrame else {
            return CGRect(
                x: frame.midX - width / 2,
                y: visibleFrame.maxY - drop,
                width: width,
                height: drop
            )
        }

        return CGRect(
            x: notch.midX - width / 2,
            y: notch.minY - drop,
            width: width,
            height: notch.height + drop
        )
    }
}
