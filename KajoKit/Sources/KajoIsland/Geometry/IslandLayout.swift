import CoreGraphics
import Foundation

/// Where the island is drawn, what it is reaching for, and which parts of the
/// screen react to the pointer, for one moment of one presentation.
public struct IslandLayout: Equatable, Sendable {

    /// How far the shape flares past its body where it meets the screen's edge.
    public static let shoulder: CGFloat = 11

    /// Transparent room for the shadow, which would otherwise be cut off.
    public static let shadowMargin: CGFloat = 20

    private static let compactWidth: CGFloat = 280

    /// The round pose a detached island opens from and closes to.
    private static let circle: CGFloat = 36

    // What to draw. The body is the visible part, below any camera housing.
    public let bodySize: CGSize
    public let topInset: CGFloat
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
    ///   - expandedSize: The size the open content asks for. Its height is limited to the screen.
    ///   - maxExpandedWidth: The widest any content can open to.
    ///   - growsFromEdge: Whether this appearance began with the lip.
    public init(
        on screen: ScreenMetrics,
        phase: IslandPresentation.Phase,
        elapsed: TimeInterval,
        motion: IslandMotion,
        expandedSize: CGSize,
        maxExpandedWidth: CGFloat,
        growsFromEdge: Bool
    ) {
        let notch = screen.notchFrame
        let isNotched = notch != nil
        let isPresented = phase != .absent
        let isRetreating = phase == .exiting
        let isInteractive = phase == .compact || phase == .expanded

        // While hidden, wait in the edge pose so the lip can grow from nothing.
        let isAttached = isNotched || growsFromEdge || phase == .absent
        let isContentVisible = isInteractive || (phase == .entering && elapsed >= motion.contentRevealDelay)

        let full = Self.settledSize(on: screen, phase: phase, expandedSize: expandedSize, growsFromEdge: growsFromEdge)
        let settled = growsFromEdge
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
        isEdgeAttached = isAttached
        isVisible = isPresented && !(motion.isReduced && isRetreating)
        self.isContentVisible = isContentVisible

        let stageWidth = max(maxExpandedWidth, notch?.width ?? 0) + 2 * (Self.shoulder + Self.shadowMargin)
        let centre = (notch ?? screen.frame).midX - screen.frame.minX
        stage = CGRect(x: centre - stageWidth / 2, y: 0, width: stageWidth, height: screen.frame.height)

        // Movement, shadows, the lip, and the way to the body take no clicks.
        clickRegion = isInteractive ? settled.offsetBy(dx: -screen.frame.minX, dy: -screen.frame.minY) : nil
        let body = isContentVisible || phase == .lip ? settled : nil
        hoverBody = body
        hoverRegions = [screen.recoverySensor]
            + (body.map { [$0.insetBy(dx: -4, dy: -4), screen.hoverCorridor(to: $0)] } ?? [])
        usesEdgeRecovery = !isNotched && (phase == .absent || growsFromEdge)
    }

    /// The size this phase comes to rest at, before any pose is applied.
    private static func settledSize(
        on screen: ScreenMetrics,
        phase: IslandPresentation.Phase,
        expandedSize: CGSize,
        growsFromEdge: Bool
    ) -> CGSize {
        if phase == .expanded {
            return CGSize(width: expandedSize.width, height: min(expandedSize.height, screen.frame.height - 120))
        }
        if phase == .lip { return screen.recoveryLipFrame.size }
        return CGSize(
            width: growsFromEdge ? screen.recoveryLipFrame.width : max(compactWidth, screen.notchFrame?.width ?? 0),
            height: screen.hasNotch ? 24 : circle
        )
    }
}
