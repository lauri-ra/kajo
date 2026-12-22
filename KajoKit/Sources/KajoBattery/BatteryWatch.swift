public struct BatteryReading: Equatable, Sendable {
    public let percent: Int
    public let isPluggedIn: Bool

    /// Can be false while plugged in. macOS pauses charging to protect the battery.
    public let isCharging: Bool

    public init(percent: Int, isPluggedIn: Bool, isCharging: Bool) {
        self.percent = percent
        self.isPluggedIn = isPluggedIn
        self.isCharging = isCharging
    }
}

public enum BatteryEvent: Equatable, Sendable { case pluggedIn, unplugged, low }

/// Turns a stream of readings into the few changes worth an alert.
public struct BatteryWatch: Equatable, Sendable {
    /// Where the battery counts as low, and where it is worth saying again.
    public static let lowLevels = [20, 10]

    public private(set) var reading: BatteryReading?

    /// The lowest level already warned about since the Mac was last plugged in.
    private var warnedLevel: Int?

    public init() {}

    /// Pass nil for a Mac without a battery. The first reading is only a starting
    /// point, so launching never causes an alert.
    public mutating func receive(_ next: BatteryReading?) -> BatteryEvent? {
        let previous = reading
        reading = next
        guard let next, !next.isPluggedIn else {
            warnedLevel = nil
            return next != nil && previous?.isPluggedIn == false ? .pluggedIn : nil
        }
        // Percentages can wobble, so a level passed once stays passed.
        if let level = Self.lowLevels.filter({ next.percent <= $0 }).min(), level < warnedLevel ?? .max {
            warnedLevel = level
            return previous == nil ? nil : .low
        }
        return previous?.isPluggedIn == true ? .unplugged : nil
    }
}
