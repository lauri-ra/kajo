import Foundation

/// What kind of response an item needs from a human. The raw strings are part of
/// the identifier that decides whether two signals describe the same item, so a
/// rename would split one item into two across an app update. A test pins them.
public enum AttentionKind: String, Codable, Sendable, CaseIterable {
    /// The agent is blocked until someone allows or refuses something.
    case approval

    /// Waiting for something other than a permission decision, such as an answer
    /// to a question.
    case input

    /// A turn finished and the result has not been looked at.
    case readyForReview

    /// Something went wrong, or a session appears to have died.
    case problem
}

/// Where an item is in its life. The distinction is what stops a resolved
/// question reappearing and a forgotten one silently disappearing.
public enum AttentionStatus: String, Codable, Sendable, CaseIterable {
    /// Still needs a human.
    case pending

    /// Dealt with, either here or in the terminal.
    case handled

    /// Reached its deadline unanswered, so it is no longer actionable — the agent
    /// will have moved on.
    case expired

    /// The user chose to stop being shown it, without acting on it.
    case dismissed
}

/// How much the underlying signal can be trusted. A provider reporting a failure
/// and Kajo noticing a session went quiet look identical on screen unless this is
/// recorded, and recording it is what lets a guess be presented more quietly.
public enum SignalConfidence: String, Codable, Sendable {
    /// The provider said so.
    case providerConfirmed

    /// Kajo worked it out. May be wrong.
    case inferred
}

/// What the agent is asking to do. Display data only: the command text exists to
/// be read by a person deciding whether to allow it, and is never run, never
/// handed to a shell, and never used to build one.
public struct ProviderAction: Codable, Sendable, Equatable {
    /// The tool being invoked, as the provider names it.
    public let toolName: String

    /// A readable rendering of the request, such as a command line or a file
    /// path. Optional because not every request has more to show than a name.
    public let displayDetail: String?

    public init(toolName: String, displayDetail: String? = nil) {
        self.toolName = toolName
        self.displayDetail = displayDetail
    }
}

/// One thing a human has to resolve. Separate from the session that produced it,
/// with its own lifetime — see `AgentSession` for why the two must not be merged.
public struct AttentionItem: Identifiable, Codable, Sendable, Equatable {
    /// Stable across repeated signals about the same event. Build it with
    /// `makeID` rather than by hand.
    public let id: String

    public let sessionID: AgentSessionID
    public let kind: AttentionKind

    public var status: AttentionStatus

    /// When this was first raised. Ordering is oldest first, so a forgotten
    /// request cannot be pushed down by newer ones.
    public let createdAt: Date

    public var resolvedAt: Date?

    /// When this stops being actionable. Absent means it waits indefinitely.
    public var expiresAt: Date?

    public let title: String
    public let summary: String?
    public let action: ProviderAction?
    public let confidence: SignalConfidence

    public init(
        id: String,
        sessionID: AgentSessionID,
        kind: AttentionKind,
        status: AttentionStatus = .pending,
        createdAt: Date,
        resolvedAt: Date? = nil,
        expiresAt: Date? = nil,
        title: String,
        summary: String? = nil,
        action: ProviderAction? = nil,
        confidence: SignalConfidence
    ) {
        self.id = id
        self.sessionID = sessionID
        self.kind = kind
        self.status = status
        self.createdAt = createdAt
        self.resolvedAt = resolvedAt
        self.expiresAt = expiresAt
        self.title = title
        self.summary = summary
        self.action = action
        self.confidence = confidence
    }
}

extension AttentionItem {
    /// Separator between the parts of an identifier. Provider identifiers are
    /// overwhelmingly hyphenated hexadecimal, which never contains it.
    static let idSeparator = ":"

    /// Builds the identifier that decides whether two signals describe the same
    /// thing: matching ones collapse into one entry, mismatched ones turn a
    /// single finished turn into three rows. `discriminator` separates items
    /// within a session — a turn or tool-call id, never anything that varies
    /// between repeat signals. Assumes no component contains the separator.
    public static func makeID(
        provider: AgentProvider,
        providerSessionID: String,
        kind: AttentionKind,
        discriminator: String
    ) -> String {
        [provider.rawValue, providerSessionID, kind.rawValue, discriminator]
            .joined(separator: idSeparator)
    }

    /// Convenience for when the session identity is already to hand.
    public static func makeID(
        sessionID: AgentSessionID,
        kind: AttentionKind,
        discriminator: String
    ) -> String {
        makeID(
            provider: sessionID.provider,
            providerSessionID: sessionID.providerSessionID,
            kind: kind,
            discriminator: discriminator
        )
    }
}
