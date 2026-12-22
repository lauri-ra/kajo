import Foundation

/// Hook payloads for checking delivery end to end from Settings.
///
/// An approval is used because ending its session clears it. A completion would
/// stay in the review queue with no way to dismiss it.
public struct ClaudeCodeTestObservation: Sendable {
    public let sessionID: AgentSessionID

    public init(id: UUID = UUID()) {
        sessionID = AgentSessionID(provider: .claudeCode, providerSessionID: "kajo-test-\(id.uuidString)")
    }

    public func requestPayload() throws -> Data {
        try payload(event: "PermissionRequest", extra: ["tool_name": .string("Test observation")])
    }

    public func endPayload() throws -> Data {
        try payload(event: "SessionEnd")
    }

    private func payload(event: String, extra: [String: JSONValue] = [:]) throws -> Data {
        let common: [String: JSONValue] = [
            "hook_event_name": .string(event),
            "session_id": .string(sessionID.providerSessionID),
            "cwd": .string("/Kajo test"),
            "transcript_path": .string(""),
        ]
        return try JSONEncoder().encode(JSONValue.object(common.merging(extra) { _, new in new }))
    }
}
