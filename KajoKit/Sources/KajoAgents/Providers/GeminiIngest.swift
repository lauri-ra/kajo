import Foundation

/// Turns Gemini CLI hook payloads into reducer events.
///
/// Gemini names neither turns nor tool calls, so both get a name here: a turn
/// the time it started, a call its place in the turn. Refusing an approval ends
/// the turn without a word, so the request stays until the next prompt or until
/// it expires.
struct GeminiIngest: Sendable {
    static let capabilities: ProviderCapabilities = [
        .sessionLifecycle, .turnLifecycle, .toolActivity, .permissionVisibility,
    ]

    /// Caps per-session memory for a session that never stops or ends cleanly.
    static let memoryLimit = 32

    /// What Gemini reports as its answer when the user stopped it before it wrote any.
    private static let noAnswer = "[no response text]"

    private struct ToolCall: Sendable {
        let id: String
        let name: String?
        let input: JSONValue?
        var isWaiting = false
    }

    private struct SessionMemory: Sendable {
        var turnID: String?
        var callCount = 0

        /// Calls that have started but not finished, oldest first.
        var open: [ToolCall] = []
    }

    private var sessions: [String: SessionMemory] = [:]

    mutating func forget(_ sessionID: String) { sessions[sessionID] = nil }

    mutating func events(from envelope: ObservationEnvelope, receivedAt: Date) -> [AgentEvent] {
        let payload = envelope.payload
        guard let name = payload["hook_event_name"]?.stringValue,
              let sessionID = payload["session_id"]?.stringValue else { return [] }
        let tool = payload["tool_name"]?.stringValue, input = payload["tool_input"]
        let time = payload["timestamp"]?.stringValue
        var memory = sessions[sessionID] ?? SessionMemory()
        var events: [AgentEvent] = []

        func add(_ kind: AgentEventKind, toolCallID: String? = nil,
                 activity: ActivitySummary? = nil, attention: AttentionPayload? = nil) {
            events.append(AgentEvent(
                sessionID: AgentSessionID(provider: .gemini, providerSessionID: sessionID), kind: kind,
                occurredAt: receivedAt, turnID: memory.turnID, toolCallID: toolCallID,
                project: ProjectIdentity(workingDirectory: payload["cwd"]?.stringValue),
                capabilities: Self.capabilities, activity: activity, attention: attention, locator: envelope.locator))
        }
        func open(_ name: String?, _ input: JSONValue?) -> Int {
            memory.callCount += 1
            let call = ToolCall(id: "\(memory.turnID ?? time ?? "turn")#\(memory.callCount)", name: name, input: input)
            memory.open = (memory.open + [call]).suffix(Self.memoryLimit)
            return memory.open.count - 1
        }
        func settleRequests() {
            for call in memory.open where call.isWaiting { add(.attentionResolved, toolCallID: call.id) }
            memory.open = []
        }

        switch name {
        case "SessionStart":
            add(.sessionStarted)

        case "BeforeAgent":
            settleRequests()
            memory = SessionMemory(turnID: time)
            add(.turnStarted)

        case "BeforeTool":
            let call = memory.open[open(tool, input)]
            add(.activityStarted, toolCallID: call.id, activity: ActivitySummary(
                label: HookText.activityLabel(tool: Self.displayName(tool), input: input), startedAt: receivedAt))

        case "Notification":
            guard payload["notification_type"]?.stringValue == "ToolPermission" else { break }
            let details = payload["details"]
            let index = Self.asked(about: details, in: memory.open) ?? open(details?["toolName"]?.stringValue, nil)
            memory.open[index].isWaiting = true
            let call = memory.open[index]
            if call.name == "ask_user" {
                add(.attentionRequested, toolCallID: call.id,
                    attention: AttentionPayload(kind: .input, title: "Question for you"))
            } else {
                add(.attentionRequested, toolCallID: call.id, attention: AttentionPayload(
                    kind: .approval, title: "Approval needed",
                    action: Self.displayName(call.name).map {
                        ProviderAction(toolName: $0, displayDetail: HookText.displayLine(
                            Self.subject(of: details) ?? HookText.requestDetail(call.input), limit: 200))
                    }))
            }

        case "AfterTool":
            let index = memory.open.firstIndex { $0.name == tool && $0.input == input }
                ?? memory.open.firstIndex { $0.name == tool && HookText.requestDetail($0.input) == HookText.requestDetail(input) }
            if let index {
                let call = memory.open.remove(at: index)
                if call.isWaiting { add(.attentionResolved, toolCallID: call.id) }
            }
            add(.activityFinished)

        case "AfterAgent":
            settleRequests()
            // Without a known start, its own time still tells it from the next one.
            memory.turnID = memory.turnID ?? time
            add(payload["prompt_response"]?.stringValue == Self.noAnswer ? .turnInterrupted : .turnCompleted)

        case "SessionEnd":
            add(.sessionEnded)

        default:
            break
        }
        sessions[sessionID] = name == "SessionEnd" ? nil : memory
        return events
    }

    /// The command or file an approval is about.
    private static func subject(of details: JSONValue?) -> String? {
        details?["command"]?.stringValue ?? details?["filePath"]?.stringValue
    }

    /// Finds the call a request is for, since it does not say. Of several alike,
    /// the first one not asked about yet. The file is absolute here, but may be
    /// relative in the call.
    private static func asked(about details: JSONValue?, in open: [ToolCall]) -> Int? {
        let subject = subject(of: details)
        let isQuestion = details?["type"]?.stringValue == "ask_user"
        let matches = open.indices.filter { index in
            if isQuestion { return open[index].name == "ask_user" }
            guard let subject, let detail = HookText.requestDetail(open[index].input) else { return false }
            return subject == detail || subject.hasSuffix("/" + detail)
        }
        return matches.first { !open[$0].isWaiting } ?? matches.last ?? open.indices.last { !open[$0].isWaiting }
    }

    /// Gemini's own names are written for the model.
    private static func displayName(_ tool: String?) -> String? {
        switch tool {
        case "run_shell_command": "Shell"
        case "read_file": "Read"
        case "write_file": "Write"
        case "replace": "Edit"
        case "web_fetch": "Fetch"
        case "google_web_search": "Web search"
        case "grep_search": "Search"
        default: tool
        }
    }
}
