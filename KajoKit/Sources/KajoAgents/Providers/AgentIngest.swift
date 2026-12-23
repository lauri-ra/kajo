import Foundation

/// Turns any provider's hook payloads into reducer events.
public struct AgentIngest: Sendable {
    private var claudeCode = ClaudeCodeIngest()
    private var codex = CodexIngest()
    private var gemini = GeminiIngest()

    public init() {}

    public mutating func events(from envelope: ObservationEnvelope, receivedAt: Date) -> [AgentEvent] {
        switch envelope.provider {
        case .claudeCode: claudeCode.events(from: envelope, receivedAt: receivedAt)
        case .codex: codex.events(from: envelope, receivedAt: receivedAt)
        case .gemini: gemini.events(from: envelope, receivedAt: receivedAt)
        }
    }

    /// For a session whose process is gone without a word, as after a crash.
    public mutating func sessionVanished(_ id: AgentSessionID, at date: Date) -> AgentEvent {
        switch id.provider {
        case .claudeCode: claudeCode.forget(id.providerSessionID)
        case .codex: codex.forget(id.providerSessionID)
        case .gemini: gemini.forget(id.providerSessionID)
        }
        return AgentEvent(sessionID: id, kind: .sessionEnded, occurredAt: date)
    }
}
