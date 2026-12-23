import Foundation

public enum HeadphoneEvent: Equatable, Sendable {
    /// The charge is nil when the headphones do not report one.
    case connected(Headphones, charge: Int?)
    case low(Headphones, charge: Int)
}

/// Turns what is connected, and how charged it is, into the few changes worth an
/// alert.
public struct HeadphoneWatch: Equatable, Sendable {
    /// Where the battery counts as low, and where it is worth saying again.
    public static let lowLevels = [20, 10]

    /// How long to wait for the charge, which can arrive after the connection.
    public static let chargeDelay: TimeInterval = 2

    /// The connection can drop and return by itself, which is not news.
    public static let dropDuration: TimeInterval = 5

    private var connected: Set<Headphones>?
    private var leftAt: [String: Date] = [:]
    private var waiting: [Headphones: Date] = [:]

    /// The lowest level already warned about since they connected.
    private var warnedLevel: [String: Int] = [:]

    public init() {}

    /// When to call `receive` again even if nothing changes, or nil.
    public var nextDeadline: Date? { waiting.values.min()?.addingTimeInterval(Self.chargeDelay) }

    /// The first call is only a starting point, so launching never causes an alert.
    public mutating func receive(_ next: Set<Headphones>, now: Date, charge: (Headphones) -> Int?) -> [HeadphoneEvent] {
        guard let previous = connected else {
            connected = next
            for headphones in next { _ = passedLowLevel(headphones, charge(headphones)) }
            return []
        }
        connected = next
        for left in previous.subtracting(next) {
            leftAt[left.id] = now
            waiting[left] = nil
        }
        for new in next.subtracting(previous) {
            if let left = leftAt.removeValue(forKey: new.id), now.timeIntervalSince(left) < Self.dropDuration { continue }
            warnedLevel[new.id] = nil
            waiting[new] = now
        }
        return next.sorted { $0.id < $1.id }.compactMap { headphones in
            let charge = charge(headphones)
            if let since = waiting[headphones] {
                guard charge != nil || now.timeIntervalSince(since) >= Self.chargeDelay else { return nil }
                waiting[headphones] = nil
                // Connecting already shows the charge, so it counts as the warning.
                _ = passedLowLevel(headphones, charge)
                return .connected(headphones, charge: charge)
            }
            guard let charge, passedLowLevel(headphones, charge) else { return nil }
            return .low(headphones, charge: charge)
        }
    }

    public static func isLow(_ charge: Int) -> Bool { lowLevels.contains { charge <= $0 } }

    /// Percentages can wobble, so a level passed once stays passed.
    private mutating func passedLowLevel(_ headphones: Headphones, _ charge: Int?) -> Bool {
        guard let charge, let level = Self.lowLevels.filter({ charge <= $0 }).min(),
              level < warnedLevel[headphones.id] ?? .max else { return false }
        warnedLevel[headphones.id] = level
        return true
    }
}
