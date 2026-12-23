import Foundation

/// Hook payloads for checking delivery end to end from Settings.
///
/// An approval is used because ending its session clears it. A completion would
/// stay in the review queue with no way to dismiss it.
public struct TestObservation: Sendable {
    public let sessionID: AgentSessionID

    public init(provider: AgentProvider, id: UUID = UUID()) {
        sessionID = AgentSessionID(provider: provider, providerSessionID: "kajo-test-\(id.uuidString)")
    }

    public func requestPayload() throws -> Data {
        switch sessionID.provider {
        case .claudeCode, .codex:
            try payload(event: "PermissionRequest", extra: ["tool_name": .string("Test observation")])
        case .gemini:
            try payload(event: "Notification", extra: [
                "notification_type": .string("ToolPermission"),
                "details": .object(["type": .string("mcp"), "toolName": .string("Test observation")]),
            ])
        case .antigravity:
            // None of its own messages asks for approval.
            try payload(event: "KajoTest", extra: [
                "toolCall": .object(["id": .string("test"), "name": .string("Test observation")]),
            ])
        }
    }

    public func endPayload() throws -> Data {
        try payload(event: sessionID.provider == .antigravity ? "KajoTestEnd" : "SessionEnd")
    }

    private func payload(event: String, extra: [String: JSONValue] = [:]) throws -> Data {
        let common: [String: JSONValue] = [
            sessionID.provider == .antigravity ? "hookEventName" : "hook_event_name": .string(event),
            sessionID.provider == .antigravity ? "conversationId" : "session_id": .string(sessionID.providerSessionID),
            "cwd": .string("/Kajo test"),
            "transcript_path": .string(""),
        ]
        return try JSONEncoder().encode(JSONValue.object(common.merging(extra) { _, new in new }))
    }
}
