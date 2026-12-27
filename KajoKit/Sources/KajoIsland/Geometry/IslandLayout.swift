import CoreGraphics
import Foundation

/// Where the island is drawn, what it is reaching for, and which parts of the
/// screen react to the pointer, for one moment of one presentation.
public struct IslandLayout: Equatable, Sendable {

    /// How far the shape flares past its body where it meets the screen's edge.
    public static let shoulder: CGFloat = 11

    /// Transparent room for the shadow, which would otherwise be cut off.
    public static let shadowMargin: CGFloat = 20

    /// Content beside the notch covers part of the menu bar for as long as it
    /// stays, so no activity may take more than this on each side.
    public static let maxSideWidth: CGFloat = 80

    /// The same limit for a floating pill, which covers the menu bar too.
    public static let maxPillWidth: CGFloat = 200

    /// Added below the open content when there is something to switch to.
    public static let switcherHeight: CGFloat = 32

    /// The corners of the open island, limited to half its height while it is low.
    public static let cardRadius: CGFloat = 28

    /// The round bubble for a second activity, as high as the pill it separates from.
    public static let bubbleSize = ScreenMetrics.pillHeight

    /// Between the island and the bubble. Small, because the bubble covers more of the menu bar.
    public static let bubbleGap: CGFloat = 6

    /// Used when closing leaves no content to measure.
    private static let defaultCompact = CompactLayout.belowNotch(width: 280, height: 24)

    /// Where a floating pill waits above the screen, far enough to hide its shadow.
    private static let hiddenOffset = -(ScreenMetrics.pillHeight + shadowMargin)

    // What to draw. The body is the visible part, below any camera housing.
    public let bodySize: CGSize

    /// How far the body's middle is from its usual place. The bubble takes its room from
    /// the island's right side, so that together they cover no more of the menu bar.
    public let bodyShift: CGFloat
    public let topInset: CGFloat

    /// The camera housing's width, or zero without one.
    public let housingWidth: CGFloat
    public let offset: CGFloat
    public let isVisible: Bool
    public let isContentVisible: Bool

    /// The drawing area inside the full-screen panel. It never follows the
    /// content's size, because resizing it would stretch text mid-animation.
    public let stage: CGRect

    /// The parts that take clicks, measured from the screen's own corner.
    public let clickRegion: CGRect?
    public let bubbleClickRegion: CGRect?

    /// The bubble's centre, measured from the middle of the body's top edge. Without a
    /// bubble it lies behind the body, which is where it comes from and returns to.
    public let bubbleCentre: CGPoint

    // Pointer regions, in global coordinates.
    public let hoverBody: CGRect?
    public let hoverRegions: [CGRect]

    /// Whether the island hangs from a camera housing instead of floating.
    public var hasHousing: Bool { housingWidth > 0 }

    /// Whether hovering has to reveal the small pill before it can expand.
    public let usesEdgeRecovery: Bool

    /// - Parameters:
    ///   - elapsed: Time since the phase began, which selects the pose.
    ///   - compact: The compact content's layout, or nil once it has gone.
    ///   - expandedSize: The size the open content asks for. Its height is limited to the screen.
    ///   - showsSwitcher: Whether the open content needs room below it for the switcher.
    ///   - maxExpandedWidth: The widest any content can open to.
    ///   - hasBubble: Whether a second activity shows beside the compact content.
    public init(
        on screen: ScreenMetrics,
        phase: IslandPresentation.Phase,
        elapsed: TimeInterval,
        motion: IslandMotion,
        compact: CompactLayout?,
        expandedSize: CGSize,
        showsSwitcher: Bool,
        maxExpandedWidth: CGFloat,
        hasBubble: Bool = false
    ) {
        let notch = screen.notchFrame
        let isPresented = phase != .absent
        let isRetreating = phase == .exiting
        let isInteractive = phase == .compact || phase == .expanded
        let isBeside = compact?.isBesideNotch ?? false
        let isContentVisible = isInteractive || (phase == .entering && elapsed >= motion.contentRevealDelay)

        let compactFrame = Self.compactFrame(of: compact ?? Self.defaultCompact, on: screen)

        var full: CGSize = switch phase {
        case .expanded:
            CGSize(width: expandedSize.width,
                   height: min(expandedSize.height + (showsSwitcher ? Self.switcherHeight : 0),
                               screen.frame.height - 120))
        case .peek:
            screen.peekFrame.size
        case .absent, .entering, .compact, .exiting:
            CGSize(width: max(compactFrame.width, notch?.width ?? 0),
                   height: compactFrame.maxY - (notch?.height ?? 0))
        }
        // Never into the housing, nor so far that a pill is shorter than two circles.
        let spare = notch.map { (full.width - $0.width) / 2 } ?? full.width - 2 * ScreenMetrics.pillHeight
        let given = hasBubble ? max(0, min(Self.bubbleGap + Self.bubbleSize, spare)) : 0
        full.width -= given
        bodyShift = -given / 2
        let settled = screen.islandFrame(width: full.width, height: full.height).offsetBy(dx: bodyShift, dy: 0)

        if motion.isReduced {
            bodySize = full
        } else if let notch {
            bodySize = isPresented && !isRetreating ? full : CGSize(width: notch.width, height: 0)
        } else {
            // A floating pill arrives and leaves as a circle.
            let isCircle = !isPresented || isRetreating || (phase == .entering && elapsed < motion.widenDelay)
            bodySize = isCircle ? CGSize(width: ScreenMetrics.pillHeight, height: ScreenMetrics.pillHeight) : full
        }

        let isAway = !isPresented || (isRetreating && elapsed >= motion.retreatTravelDelay)
        if notch != nil { offset = 0 }
        else { offset = isAway && !motion.isReduced ? Self.hiddenOffset : ScreenMetrics.pillGap }

        topInset = notch?.height ?? 0
        housingWidth = notch?.width ?? 0
        isVisible = isPresented && !(motion.isReduced && isRetreating)
        self.isContentVisible = isContentVisible

        let widestCompact = max(housingWidth + 2 * Self.maxSideWidth, Self.maxPillWidth)
        let stageWidth = max(max(maxExpandedWidth, widestCompact) + 2 * (Self.shoulder + Self.shadowMargin),
                             widestCompact + 2 * (Self.bubbleGap + Self.bubbleSize))
        let centre = (notch ?? screen.frame).midX - screen.frame.minX
        stage = CGRect(x: centre - stageWidth / 2, y: 0, width: stageWidth, height: screen.frame.height)

        // Movement, shadows, and the small pill take no clicks. Nor does content
        // beside the notch, which stays over the menu bar.
        clickRegion = isInteractive && !isBeside ? settled.offsetBy(dx: -screen.frame.minX, dy: -screen.frame.minY) : nil
        let body = isContentVisible || phase == .peek ? settled : nil
        hoverBody = body

        // Tucked in as far as the round corner of the open island, which would not cover it further out.
        bubbleCentre = CGPoint(
            x: hasBubble ? bodySize.width / 2 + Self.bubbleGap + Self.bubbleSize / 2
                : max(0, bodySize.width / 2 - Self.cardRadius),
            y: (notch?.height ?? Self.bubbleSize) / 2)
        let bubble = hasBubble ? CGRect(
            x: settled.midX + bubbleCentre.x - Self.bubbleSize / 2,
            y: settled.maxY - bubbleCentre.y - Self.bubbleSize / 2,
            width: Self.bubbleSize, height: Self.bubbleSize) : nil
        bubbleClickRegion = bubble?.offsetBy(dx: -screen.frame.minX, dy: -screen.frame.minY)

        // The margin also covers the gap above a floating pill.
        let bodyRegion = body?.insetBy(dx: -4, dy: -4).intersection(screen.frame)
        var sensor = screen.recoverySensor
        // The sensor is wider than a short pill. Under the bubble it would open the
        // island when the pointer came to click the bubble.
        if bubble != nil, let bodyRegion { sensor.size.width = min(sensor.maxX, bodyRegion.maxX) - sensor.minX }
        hoverRegions = [sensor] + (bodyRegion.map { [$0] } ?? [])
        usesEdgeRecovery = notch == nil && [.absent, .peek, .exiting].contains(phase)
    }

    /// The fixed space compact content is laid out in while the body moves
    /// around it. Its origin is measured down from the top of the screen.
    public static func compactFrame(of compact: CompactLayout, on screen: ScreenMetrics) -> CGRect {
        let notch = screen.notchFrame
        switch compact {
        case .belowNotch(let width, let height):
            return CGRect(x: 0, y: notch?.height ?? 0, width: width,
                          height: notch == nil ? max(height, ScreenMetrics.pillHeight) : height)
        case .besideNotch(let sideWidth, let pillWidth):
            let sides = 2 * min(max(0, sideWidth), maxSideWidth)
            guard let notch else {
                return CGRect(x: 0, y: 0, width: min(pillWidth ?? sides, maxPillWidth), height: ScreenMetrics.pillHeight)
            }
            return CGRect(x: 0, y: 0, width: notch.width + sides, height: notch.height)
        }
    }
}
