import Foundation

public enum AgentProvider: String, Codable, Sendable, CaseIterable {
    case claudeCode
    case codex
    case gemini
    case antigravity

    public var displayName: String {
        switch self {
        case .claudeCode: "Claude"
        case .codex: "Codex"
        case .gemini: "Gemini"
        case .antigravity: "Antigravity"
        }
    }
}
