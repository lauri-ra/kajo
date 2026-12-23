import Foundation

/// Turns Codex hook payloads into reducer events.
///
/// Much like Claude Code's, with two differences that matter: a turn that is
/// stopped by the user says so, and a refused approval does not end the turn.
/// Nothing reports the refusal itself, so the request stays until the turn ends.
struct CodexIngest: Sendable {
    static let capabilities: ProviderCapabilities = [
        .sessionLifecycle, .turnLifecycle, .toolActivity, .permissionVisibility,
    ]

    /// Caps per-session memory for a session that never stops or ends cleanly.
    static let memoryLimit = 32

    private struct ToolCall: Sendable, Equatable {
        let id: String?
        let turnID: String?
        let name: String?
        let input: JSONValue?
    }

    private struct SessionMemory: Sendable {
        /// Calls that have started but not finished, oldest first.
        var open: [ToolCall] = []

        /// Calls that asked for approval and are not known to have been answered.
        var waiting: [ToolCall] = []
    }

    private var sessions: [String: SessionMemory] = [:]

    mutating func forget(_ sessionID: String) { sessions[sessionID] = nil }

    mutating func events(from envelope: ObservationEnvelope, receivedAt: Date) -> [AgentEvent] {
        let payload = envelope.payload
        guard let name = payload["hook_event_name"]?.stringValue,
              let sessionID = payload["session_id"]?.stringValue,
              // Subagents report under the main session, whose row is not about them.
              payload["agent_id"]?.stringValue == nil else { return [] }
        let turnID = payload["turn_id"]?.stringValue
        let tool = payload["tool_name"]?.stringValue, input = payload["tool_input"]
        var memory = sessions[sessionID] ?? SessionMemory()
        var events: [AgentEvent] = []

        func add(_ kind: AgentEventKind, turnID: String? = turnID, toolCallID: String? = nil,
                 activity: ActivitySummary? = nil, attention: AttentionPayload? = nil) {
            events.append(AgentEvent(
                sessionID: AgentSessionID(provider: .codex, providerSessionID: sessionID), kind: kind,
                occurredAt: receivedAt, turnID: turnID, toolCallID: toolCallID,
                project: ProjectIdentity(workingDirectory: payload["cwd"]?.stringValue),
                capabilities: Self.capabilities, activity: activity, attention: attention, locator: envelope.locator))
        }
        func settleApprovals() {
            for call in memory.waiting { add(.attentionResolved, turnID: call.turnID, toolCallID: call.id) }
            memory = SessionMemory()
        }

        switch name {
        case "SessionStart":
            // Compacting reports a start in the middle of a turn, which must not
            // make a working session look unused.
            if payload["source"]?.stringValue != "compact" { add(.sessionStarted) }

        case "UserPromptSubmit":
            settleApprovals()
            add(.turnStarted)

        case "PreToolUse":
            let call = ToolCall(id: payload["tool_use_id"]?.stringValue, turnID: turnID, name: tool, input: input)
            memory.open = (memory.open + [call]).suffix(Self.memoryLimit)
            add(.activityStarted, toolCallID: call.id,
                activity: ActivitySummary(label: HookText.activityLabel(tool: tool, input: Self.readable(input)),
                                          startedAt: receivedAt))

        case "PermissionRequest":
            // Does not say which call it is for, and adds a description to that
            // call's input. The newest match is the one being asked about.
            let asked = input?.without("description")
            let call = memory.open.last { $0.name == tool && $0.input == asked }
                ?? ToolCall(id: nil, turnID: turnID, name: tool, input: asked)
            if !memory.waiting.contains(call) { memory.waiting = (memory.waiting + [call]).suffix(Self.memoryLimit) }
            add(.attentionRequested, toolCallID: call.id, attention: AttentionPayload(
                kind: .approval, title: "Approval needed",
                action: tool.map {
                    ProviderAction(toolName: $0, displayDetail: HookText.displayLine(
                        HookText.requestDetail(Self.readable(asked)), limit: 200))
                }))

        case "PostToolUse":
            let id = payload["tool_use_id"]?.stringValue
            memory.open.removeAll { $0.id == id }
            if let index = memory.waiting.firstIndex(where: { $0.id == id }) {
                add(.attentionResolved, turnID: memory.waiting.remove(at: index).turnID, toolCallID: id)
            }
            add(.activityFinished)

        case "Stop":
            settleApprovals()
            add(.turnCompleted)

        case "Interrupt":
            settleApprovals()
            add(.turnInterrupted)

        case "SessionEnd":
            add(.sessionEnded)

        default:
            break
        }
        sessions[sessionID] = name == "SessionEnd" ? nil : memory
        return events
    }

    /// File edits arrive as a whole patch, of which only the file is worth showing.
    private static func readable(_ input: JSONValue?) -> JSONValue? {
        guard let patch = input?["command"]?.stringValue, patch.hasPrefix("*** Begin Patch"),
              let file = patch.firstMatch(of: /\*\*\* (?:Add|Update|Delete) File: (.+)/) else { return input }
        return .object(["file_path": .string(String(file.1))])
    }
}

private extension JSONValue {
    func without(_ key: String) -> JSONValue {
        guard case .object(var fields) = self else { return self }
        fields[key] = nil
        return .object(fields)
    }
}
