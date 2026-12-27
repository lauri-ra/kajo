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
        auxiliaryTopLeftArea: CGRect? = nil,
        auxiliaryTopRightArea: CGRect? = nil,
        safeAreaTop: CGFloat = 0
    ) {
        self.frame = frame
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
    /// the island is a pill floating inside the menu bar instead.
    public var hasNotch: Bool { notchFrame != nil }
}

// MARK: - The island

extension ScreenMetrics {

    /// The floating pill's height. It leaves the same gap above and below in the
    /// 30 pt menu bar, so the pill never touches a window underneath.
    public static let pillHeight: CGFloat = 26

    /// Between the top of the screen and the floating pill, or the card it opens into.
    public static let pillGap: CGFloat = 2

    /// The small empty pill that answers a pointer waiting at the top edge.
    public var peekFrame: CGRect { islandFrame(width: 72, height: Self.pillHeight) }

    /// The island at a chosen size. The top edge and the centre never depend on
    /// the size, so growing never appears to move it.
    ///
    /// With a camera housing, the height counts from the housing's lower edge but
    /// the rect starts at the top of the screen. Nothing drawn behind the housing
    /// is visible, but the pixels either side of it are, so the island appears to
    /// swallow the housing instead of hanging underneath it.
    public func islandFrame(width: CGFloat, height: CGFloat) -> CGRect {
        guard let notch = notchFrame else {
            return CGRect(x: frame.midX - width / 2, y: frame.maxY - Self.pillGap - height,
                          width: width, height: height)
        }
        // The housing is not quite centred on the screen, so its own centre counts.
        return CGRect(x: notch.midX - width / 2, y: notch.minY - height,
                      width: width, height: notch.height + height)
    }
}
