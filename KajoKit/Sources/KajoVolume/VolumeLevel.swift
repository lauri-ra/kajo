public struct VolumeLevel: Equatable, Sendable {
    /// The same number of steps macOS uses, each split in four for fine changes.
    public static let steps = 16.0
    public static let fineSteps = 64.0

    /// From 0 to 1. Kept while muted, so unmuting returns to it.
    public var level: Double
    public var isMuted: Bool

    public init(level: Double, isMuted: Bool) {
        self.level = min(max(0, level), 1)
        self.isMuted = isMuted
    }

    /// What can be heard.
    public var audible: Double { isMuted ? 0 : level }

    /// The result of one key press. A level between two steps, set with a slider,
    /// moves to the next step rather than past it.
    public func pressing(_ key: VolumeKey, isFine: Bool = false) -> VolumeLevel {
        let steps = isFine ? Self.fineSteps : Self.steps
        // Devices round what they are given, so being almost on a step counts as on it.
        let tolerance = 0.05
        let position = level * steps
        switch key {
        case .up: return VolumeLevel(level: ((position + tolerance).rounded(.down) + 1) / steps, isMuted: false)
        case .down: return VolumeLevel(level: ((position - tolerance).rounded(.up) - 1) / steps, isMuted: false)
        case .mute: return VolumeLevel(level: level, isMuted: !isMuted)
        }
    }
}
