/// Steps through a level from 0 to 1 the way the macOS keys do.
public enum LevelStep {
    /// The same number of steps macOS uses, each split in four for fine changes.
    private static let steps = 16.0
    private static let fineSteps = 64.0

    /// Devices round what they are given, so being almost on a step counts as on it.
    private static let tolerance = 0.05

    /// A level between two steps, set with a slider, moves to the next step rather
    /// than past it.
    public static func up(from level: Double, isFine: Bool) -> Double {
        let steps = isFine ? fineSteps : steps
        return min(1, ((level * steps + tolerance).rounded(.down) + 1) / steps)
    }

    public static func down(from level: Double, isFine: Bool) -> Double {
        let steps = isFine ? fineSteps : steps
        return max(0, ((level * steps - tolerance).rounded(.up) - 1) / steps)
    }

    fileprivate static let limitTolerance = tolerance / fineSteps
}

/// The end of the range, when a key asks for more than there is.
public enum LevelLimit: Equatable, Sendable {
    case minimum, maximum

    /// Nil if the key still had somewhere to go from this level.
    public init?(pressing key: ControlKey, at level: Double) {
        switch key {
        case .volumeUp, .brightnessUp:
            guard level >= 1 - LevelStep.limitTolerance else { return nil }
            self = .maximum
        case .volumeDown, .brightnessDown:
            guard level <= LevelStep.limitTolerance else { return nil }
            self = .minimum
        case .mute: return nil
        }
    }
}

public struct VolumeLevel: Equatable, Sendable {
    /// From 0 to 1. Kept while muted, so unmuting returns to it.
    public var level: Double
    public var isMuted: Bool

    public init(level: Double, isMuted: Bool) {
        self.level = min(max(0, level), 1)
        self.isMuted = isMuted
    }

    /// What can be heard.
    public var audible: Double { isMuted ? 0 : level }

    /// Nil for a key that has nothing to do with sound.
    public func pressing(_ key: ControlKey, isFine: Bool = false) -> VolumeLevel? {
        switch key {
        case .volumeUp: VolumeLevel(level: LevelStep.up(from: level, isFine: isFine), isMuted: false)
        case .volumeDown: VolumeLevel(level: LevelStep.down(from: level, isFine: isFine), isMuted: false)
        case .mute: VolumeLevel(level: level, isMuted: !isMuted)
        case .brightnessUp, .brightnessDown: nil
        }
    }
}
