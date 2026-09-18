import Foundation

public enum NotificationCategory: String, Codable, CaseIterable, Sendable {
    case approval, input, confirmedFailure, inferredProblem, completion, activity

    public var title: String {
        switch self {
        case .approval: "Approvals"
        case .input: "Input requests"
        case .confirmedFailure: "Confirmed failures"
        case .inferredProblem: "Inferred problems"
        case .completion: "Completions"
        case .activity: "Ordinary activity"
        }
    }

    public var isBlocked: Bool { self != .completion && self != .activity }
}

/// A value snapshot. Storage belongs to the app; queue ordering is independent.
public struct NotificationPreferences: Codable, Equatable, Sendable {
    public var enabled: Set<NotificationCategory>
    public var order: [NotificationCategory]
    public var duration: TimeInterval
    public var overrides: [NotificationCategory: TimeInterval]

    public init(
        enabled: Set<NotificationCategory> = [.approval, .input, .confirmedFailure, .completion],
        order: [NotificationCategory] = NotificationCategory.allCases,
        duration: TimeInterval = 5,
        overrides: [NotificationCategory: TimeInterval] = [.completion: 3]
    ) {
        self.enabled = enabled
        self.order = order
        self.duration = duration
        self.overrides = overrides
    }

    public static let defaults = NotificationPreferences()

    public var validated: Self {
        var result = self
        var seen: Set<NotificationCategory> = []
        result.order = (order + NotificationCategory.allCases).filter { seen.insert($0).inserted }
        result.duration = Self.validDuration(duration) ? duration : Self.defaults.duration
        result.overrides = overrides.filter { Self.validDuration($0.value) }
        return result
    }

    public static func restored(from data: Data?) -> Self {
        guard let data, let value = try? JSONDecoder().decode(Self.self, from: data) else {
            return .defaults
        }
        return value.validated
    }

    public func hold(for category: NotificationCategory) -> TimeInterval {
        let safe = validated
        return safe.overrides[category] ?? safe.duration
    }

    public func rank(of category: NotificationCategory) -> Int {
        validated.order.firstIndex(of: category) ?? NotificationCategory.allCases.count
    }

    private static func validDuration(_ value: TimeInterval) -> Bool {
        value.isFinite && (1...30).contains(value)
    }
}
