import Foundation

/// Turns Antigravity hook payloads into reducer events.
///
/// No hook says that a tool call waits for approval. `AntigravityStepWatcher`
/// finds that out and reports it through `approval`.
struct AntigravityIngest: Sendable {
    static let capabilities: ProviderCapabilities = [
        .sessionLifecycle, .turnLifecycle, .toolActivity, .permissionVisibility,
    ]

    private struct SessionMemory: Sendable {
        var turnID: String?

        /// Tool calls waiting for the user, with the conversation each is in. A
        /// subagent has its own conversation and its own turns.
        var waiting: [(call: String, conversation: String)] = []
    }

    /// The parts every payload shares. Subagents count towards the main session.
    private struct Source {
        let conversation: String
        let session: String
        var isSubagent: Bool { conversation != session }

        init?(_ payload: JSONValue) {
            guard let conversation = payload["conversationId"]?.stringValue else { return nil }
            self.conversation = conversation
            session = payload["rootConversationId"]?.stringValue ?? conversation
        }
    }

    private var sessions: [String: SessionMemory] = [:]

    mutating func forget(_ sessionID: String) { sessions[sessionID] = nil }

    mutating func events(from envelope: ObservationEnvelope, receivedAt: Date) -> [AgentEvent] {
        let payload = envelope.payload
        guard let source = Source(payload), let name = payload["hookEventName"]?.stringValue else { return [] }
        var memory = sessions[source.session] ?? SessionMemory()
        var events: [AgentEvent] = []

        func add(_ kind: AgentEventKind, toolCallID: String? = nil, activity: ActivitySummary? = nil) {
            events.append(Self.event(kind, source, envelope, receivedAt, turnID: memory.turnID,
                                     toolCallID: toolCallID, activity: activity))
        }
        func settle(where matches: ((call: String, conversation: String)) -> Bool) {
            for waiting in memory.waiting where matches(waiting) { add(.attentionResolved, toolCallID: waiting.call) }
            memory.waiting.removeAll(where: matches)
        }

        switch name {
        case "SessionStart":
            if !source.isSubagent { add(.sessionStarted) }

        case "PreInvocation":
            // The model is asked again only once every earlier call is answered.
            settle { $0.conversation == source.conversation }
            // Each turn starts further into the conversation, which names it.
            if !source.isSubagent, payload["invocationNum"] == .number(0) {
                memory.turnID = payload["initialNumSteps"]?.numberValue.map { "step \($0)" }
                add(.turnStarted)
            }

        case "PreToolUse":
            guard !source.isSubagent else { break }
            add(.activityStarted, toolCallID: Self.callID(payload), activity: ActivitySummary(
                label: HookText.activityLabel(tool: Self.toolName(payload), input: Self.input(payload)),
                startedAt: receivedAt))

        case "PostToolUse":
            let id = Self.callID(payload)
            settle { $0.call == id }
            if !source.isSubagent { add(.activityFinished) }

        case "Stop":
            settle { $0.conversation == source.conversation }
            guard !source.isSubagent else { break }
            switch payload["terminationReason"]?.stringValue {
            case "USER_CANCELED": add(.turnInterrupted)
            case "ERROR": add(.turnFailed)
            // Commands still run in the background, after which it goes on.
            case _ where payload["fullyIdle"] == .bool(false): add(.activityFinished)
            default: add(.turnCompleted)
            }

        // The next two are sent only by `TestObservation`.
        case "KajoTest":
            return approval(for: envelope, isWaiting: true, at: receivedAt)

        case "KajoTestEnd":
            add(.sessionEnded)
            memory = SessionMemory()

        default:
            break
        }
        sessions[source.session] = memory
        return events
    }

    /// Call when a tool call starts or stops waiting, with the message that announced the call.
    mutating func approval(for envelope: ObservationEnvelope, isWaiting: Bool, at date: Date) -> [AgentEvent] {
        let payload = envelope.payload
        guard let source = Source(payload), let id = Self.callID(payload) else { return [] }
        var memory = sessions[source.session] ?? SessionMemory()
        defer { sessions[source.session] = memory }
        guard memory.waiting.contains(where: { $0.call == id }) != isWaiting else { return [] }

        guard isWaiting else {
            memory.waiting.removeAll { $0.call == id }
            return [Self.event(.attentionResolved, source, envelope, date, turnID: memory.turnID, toolCallID: id)]
        }
        memory.waiting.append((id, source.conversation))
        let attention = payload["toolCall"]?["name"]?.stringValue == "ask_question"
            ? AttentionPayload(kind: .input, title: "Question for you")
            : AttentionPayload(kind: .approval, title: "Approval needed", action: Self.toolName(payload).map {
                ProviderAction(toolName: $0, displayDetail: HookText.displayLine(
                    HookText.requestDetail(Self.input(payload)), limit: 200))
            })
        return [Self.event(.attentionRequested, source, envelope, date, turnID: memory.turnID,
                           toolCallID: id, attention: attention)]
    }

    private static func event(
        _ kind: AgentEventKind, _ source: Source, _ envelope: ObservationEnvelope, _ date: Date, turnID: String?,
        toolCallID: String? = nil, activity: ActivitySummary? = nil, attention: AttentionPayload? = nil
    ) -> AgentEvent {
        AgentEvent(
            sessionID: AgentSessionID(provider: .antigravity, providerSessionID: source.session), kind: kind,
            occurredAt: date, turnID: turnID, toolCallID: toolCallID,
            project: ProjectIdentity(workingDirectory: envelope.payload["cwd"]?.stringValue),
            capabilities: capabilities, activity: activity, attention: attention, locator: envelope.locator)
    }

    private static func callID(_ payload: JSONValue) -> String? { payload["toolCall"]?["id"]?.stringValue }

    /// The call's arguments, under the names the other agents use.
    private static func input(_ payload: JSONValue) -> JSONValue? {
        let arguments = payload["toolCall"]?["args"]
        let names = ["CommandLine": "command", "Path": "file_path", "toolSummary": "description", "query": "pattern"]
        return .object(names.reduce(into: [:]) { fields, name in fields[name.value] = arguments?[name.key] })
    }

    /// Antigravity's own names are written for the model.
    private static func toolName(_ payload: JSONValue) -> String? {
        switch payload["toolCall"]?["name"]?.stringValue {
        case "run_command": "Shell"
        case "read_file": "Read"
        case "write_file": "Write"
        case "edit_file": "Edit"
        case "search_web": "Web search"
        case "call_mcp_tool": payload["toolCall"]?["args"]?["ToolName"]?.stringValue ?? "MCP tool"
        case let name: name
        }
    }
}
