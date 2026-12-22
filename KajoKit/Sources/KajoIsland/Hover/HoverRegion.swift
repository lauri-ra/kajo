import CoreGraphics

/// Hover sensors include their boundary, especially the physical screen edge.
/// Click regions deliberately keep their separate, stricter hit testing.
public enum HoverRegion {
    public static func contains(_ point: CGPoint, in rect: CGRect) -> Bool {
        guard !rect.isEmpty, !rect.isNull else { return false }
        return point.x >= rect.minX && point.x <= rect.maxX
            && point.y >= rect.minY && point.y <= rect.maxY
    }
}
