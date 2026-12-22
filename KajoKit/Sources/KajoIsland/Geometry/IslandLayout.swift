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

    /// Added below the open content when there is something to switch to.
    public static let switcherHeight: CGFloat = 32

    /// Used when closing leaves no content to measure.
    private static let defaultCompact = CompactLayout.belowNotch(width: 280, height: 24)

    /// The round pose a detached island opens from and closes to.
    private static let circle: CGFloat = 36

    // What to draw. The body is the visible part, below any camera housing.
    public let bodySize: CGSize
    public let topInset: CGFloat

    /// The camera housing's width, or zero without one.
    public let housingWidth: CGFloat
    public let offset: CGFloat
    public let isEdgeAttached: Bool
    public let isVisible: Bool
    public let isContentVisible: Bool

    /// The drawing area inside the full-screen panel. It never follows the
    /// content's size, because resizing it would stretch text mid-animation.
    public let stage: CGRect

    /// The only part that takes clicks, measured from the screen's own corner.
    public let clickRegion: CGRect?

    // Pointer regions, in global coordinates.
    public let hoverBody: CGRect?
    public let hoverRegions: [CGRect]

    /// Whether hovering has to reveal the lip before it can expand.
    public let usesEdgeRecovery: Bool

    /// - Parameters:
    ///   - elapsed: Time since the phase began, which selects the pose.
    ///   - compact: The compact content's layout, or nil once it has gone.
    ///   - expandedSize: The size the open content asks for. Its height is limited to the screen.
    ///   - showsSwitcher: Whether the open content needs room below it for the switcher.
    ///   - maxExpandedWidth: The widest any content can open to.
    ///   - growsFromEdge: Whether this appearance began with the lip.
    public init(
        on screen: ScreenMetrics,
        phase: IslandPresentation.Phase,
        elapsed: TimeInterval,
        motion: IslandMotion,
        compact: CompactLayout?,
        expandedSize: CGSize,
        showsSwitcher: Bool,
        maxExpandedWidth: CGFloat,
        growsFromEdge: Bool
    ) {
        let notch = screen.notchFrame
        let isNotched = notch != nil
        let isPresented = phase != .absent
        let isRetreating = phase == .exiting
        let isInteractive = phase == .compact || phase == .expanded

        // While hidden, wait in the edge pose so the lip can grow from nothing.
        // Content beside the notch stays at the edge too: a floating capsule
        // would permanently cover window title bars.
        let isBeside = compact?.isBesideNotch ?? false
        let hangsFromEdge = growsFromEdge || isBeside
        let isAttached = isNotched || hangsFromEdge || phase == .absent
        let isContentVisible = isInteractive || (phase == .entering && elapsed >= motion.contentRevealDelay)

        let compactFrame = Self.compactFrame(of: compact ?? Self.defaultCompact, on: screen)

        let full: CGSize = switch phase {
        case .expanded:
            CGSize(width: expandedSize.width,
                   height: min(expandedSize.height + (showsSwitcher ? Self.switcherHeight : 0),
                               screen.frame.height - 120))
        case .lip:
            screen.recoveryLipFrame.size
        case .absent, .entering, .compact, .exiting:
            CGSize(width: growsFromEdge ? screen.recoveryLipFrame.width : max(compactFrame.width, notch?.width ?? 0),
                   height: compactFrame.maxY - (notch?.height ?? 0))
        }
        let settled = hangsFromEdge && !isNotched
            ? screen.edgeAttachedFrame(width: full.width, height: full.height)
            : screen.transientBodyFrame(width: full.width, height: full.height)

        if motion.isReduced {
            bodySize = full
        } else if isAttached {
            bodySize = isPresented && !isRetreating
                ? full : CGSize(width: notch?.width ?? ScreenMetrics.housinglessIslandWidth, height: 0)
        } else {
            let isCircle = isRetreating || (phase == .entering && elapsed < motion.widenDelay)
            bodySize = CGSize(width: isCircle ? Self.circle : full.width, height: full.height)
        }

        let hasLeft = isRetreating && elapsed >= motion.retreatTravelDelay && !motion.isReduced
        if isAttached { offset = 0 }
        else { offset = hasLeft ? -56 : screen.frame.maxY - settled.maxY }

        topInset = notch?.height ?? 0
        housingWidth = notch?.width ?? 0
        isEdgeAttached = isAttached
        isVisible = isPresented && !(motion.isReduced && isRetreating)
        self.isContentVisible = isContentVisible

        let stageWidth = max(maxExpandedWidth, housingWidth + 2 * Self.maxSideWidth) + 2 * (Self.shoulder + Self.shadowMargin)
        let centre = (notch ?? screen.frame).midX - screen.frame.minX
        stage = CGRect(x: centre - stageWidth / 2, y: 0, width: stageWidth, height: screen.frame.height)

        // Movement, shadows, the lip, and the way to the body take no clicks.
        // Nor does content beside the notch, which stays over the menu bar.
        clickRegion = isInteractive && !isBeside ? settled.offsetBy(dx: -screen.frame.minX, dy: -screen.frame.minY) : nil
        let body = isContentVisible || phase == .lip ? settled : nil
        hoverBody = body
        hoverRegions = [screen.recoverySensor]
            + (body.map { [$0.insetBy(dx: -4, dy: -4), screen.hoverCorridor(to: $0)] } ?? [])
        usesEdgeRecovery = !isNotched && (phase == .absent || growsFromEdge)
    }

    /// The fixed space compact content is laid out in while the body moves
    /// around it. Its origin is measured down from the top of the screen.
    public static func compactFrame(of compact: CompactLayout, on screen: ScreenMetrics) -> CGRect {
        let notch = screen.notchFrame
        switch compact {
        case .belowNotch(let width, let height):
            return CGRect(x: 0, y: notch?.height ?? 0, width: width,
                          height: notch == nil ? max(height, circle) : height)
        case .besideNotch(let sideWidth):
            let sides = 2 * min(max(0, sideWidth), maxSideWidth)
            // Without a notch, match the lip, so moving between them is steady.
            return CGRect(x: 0, y: 0,
                          width: notch.map { $0.width + sides } ?? max(sides, ScreenMetrics.housinglessIslandWidth),
                          height: notch?.height ?? screen.menuBarHeight)
        }
    }
}
