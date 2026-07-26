import Foundation

/// What a particular provider version can actually report, so the interface can
/// avoid showing buttons that silently do nothing. A capability may only be
/// claimed once observed working — a guess from a version number is not
/// evidence.
public struct ProviderCapabilities: OptionSet, Codable, Sendable {
    public let rawValue: Int

    public init(rawValue: Int) {
        self.rawValue = rawValue
    }

    /// Reports when sessions begin and end.
    public static let sessionLifecycle = Self(rawValue: 1 << 0)

    /// Reports when an individual request-and-response turn begins and ends.
    public static let turnLifecycle = Self(rawValue: 1 << 1)

    /// Reports individual tool calls, which is what makes a live "currently
    /// doing X" label possible.
    public static let toolActivity = Self(rawValue: 1 << 2)

    /// Reports that the agent is waiting for permission. Enough to show that
    /// something is blocked, without being able to unblock it.
    public static let permissionVisibility = Self(rawValue: 1 << 3)

    /// Accepts an answer to a permission request. Strictly more than
    /// `permissionVisibility` — a provider can have the first without the second.
    public static let permissionDecision = Self(rawValue: 1 << 4)

    /// Reports that the agent is waiting for something other than a permission
    /// decision, such as an answer to a question.
    public static let inputVisibility = Self(rawValue: 1 << 5)

    /// Reports failures explicitly, rather than leaving them to be inferred from
    /// a session going quiet.
    public static let failureSignal = Self(rawValue: 1 << 6)

    /// Supplies a message on completion that is worth showing to a human.
    public static let completionMessage = Self(rawValue: 1 << 7)

    /// Supplies enough context to return to the exact originating session rather
    /// than merely the right application.
    public static let exactSessionFocus = Self(rawValue: 1 << 8)
}
