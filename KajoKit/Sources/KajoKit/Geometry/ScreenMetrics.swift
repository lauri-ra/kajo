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

    /// Where the resting island draws, hanging `height` points from the top.
    ///
    /// Never inside the housing itself. That region is a cutout with no display
    /// behind it, so anything drawn there is invisible — hanging directly beneath
    /// is both the only way to be seen and what makes the island read as the
    /// housing growing rather than as something floating separately.
    ///
    /// On a screen with no housing it hangs from the bottom of the menu bar
    /// instead, which is the closest equivalent edge.
    public func restingIslandFrame(height: CGFloat) -> CGRect {
        let notch = notchFrame

        let width = notch?.width ?? Self.housinglessIslandWidth
        let centreX = notch?.midX ?? frame.midX
        let topEdge = notch?.minY ?? visibleFrame.maxY

        return CGRect(x: centreX - width / 2, y: topEdge - height, width: width, height: height)
    }
}
