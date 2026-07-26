import Foundation

/// Where a session currently stands. Says nothing about whether a human is
/// needed — that is tracked separately as attention items, because one running
/// session can be waiting on two approvals while still working.
public enum SessionPhase: String, Codable, Sendable, CaseIterable {
    /// Seen, but not yet known to be doing anything.
    case starting

    /// Actively working.
    case running

    /// Alive and waiting for the user to say something next.
    case idle

    /// Finished cleanly, confirmed by the provider.
    case ended

    /// Believed dead, but never confirmed. Kept apart from `ended` because a
    /// guess must not be presented with the same certainty as a fact.
    case stale

    /// Alive, but with too little information to say more. An honest gap beats a
    /// plausible-looking invention.
    case unknown
}

/// A short description of what an agent is doing right now.
public struct ActivitySummary: Codable, Sendable, Equatable {
    /// Brief enough for one line, such as "running tests". Shortened and cleaned
    /// where it entered the system, so it is already safe to render.
    public let label: String

    /// Captured rather than read at render time, so elapsed time stays testable.
    public let startedAt: Date

    public init(label: String, startedAt: Date) {
        self.label = label
        self.startedAt = startedAt
    }
}

/// One running agent session.
///
/// Deliberately not the same type as an attention item, and the two must never
/// be merged. A list of sessions with statuses is a dashboard; the goal is a
/// queue ordered by what needs a person, and those are different screens.
public struct AgentSession: Identifiable, Codable, Sendable, Equatable {
    public let id: AgentSessionID

    public var phase: SessionPhase
    public var project: ProjectIdentity

    /// How to get back to this session. Absent until enough context is captured.
    public var locator: SessionLocator?

    /// What this session's provider can report, so the interface can avoid
    /// offering actions that would do nothing.
    public var capabilities: ProviderCapabilities

    public var startedAt: Date

    /// When anything was last heard. The input to deciding a session has gone
    /// quiet for too long.
    public var lastActivityAt: Date

    public var endedAt: Date?

    public var currentActivity: ActivitySummary?

    /// Forwarded from the identifier rather than stored again, so two copies of
    /// one fact cannot disagree after an edit.
    public var provider: AgentProvider { id.provider }
    public var providerSessionID: String { id.providerSessionID }

    public init(
        id: AgentSessionID,
        phase: SessionPhase,
        project: ProjectIdentity,
        locator: SessionLocator? = nil,
        capabilities: ProviderCapabilities = [],
        startedAt: Date,
        lastActivityAt: Date,
        endedAt: Date? = nil,
        currentActivity: ActivitySummary? = nil
    ) {
        self.id = id
        self.phase = phase
        self.project = project
        self.locator = locator
        self.capabilities = capabilities
        self.startedAt = startedAt
        self.lastActivityAt = lastActivityAt
        self.endedAt = endedAt
        self.currentActivity = currentActivity
    }
}
