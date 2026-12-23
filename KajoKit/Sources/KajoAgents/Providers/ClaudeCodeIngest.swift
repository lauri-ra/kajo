import Foundation

/// Turns Claude Code hook payloads into reducer events.
///
/// Stateful because some payloads only make sense next to earlier ones: an
/// approval carries no tool call id, and the stop closing a synthetic turn cannot
/// tell it was synthetic. That memory lives here so the reducer stays
/// provider-neutral. Every event is stamped with the supplied receipt time.
public struct ClaudeCodeIngest: Sendable {

    /// Only what these hooks have been seen to report in captured sessions.
    public static let capabilities: ProviderCapabilities = [
        .sessionLifecycle, .turnLifecycle, .toolActivity, .permissionVisibility,
    ]

    /// Caps per-session memory for a session that never stops or ends cleanly.
    static let memoryLimit = 32

    private var sessions: [String: SessionMemory] = [:]

    public init() {}

    /// Anything that is not a decodable Claude Code payload yields no events.
    public mutating func events(from envelope: ObservationEnvelope, receivedAt: Date) -> [AgentEvent] {
        guard envelope.provider == .claudeCode,
              let data = try? JSONEncoder().encode(envelope.payload),
              let payload = try? JSONDecoder().decode(ClaudeCodeHookPayload.self, from: data)
        else { return [] }
        return events(from: payload, locator: envelope.locator, receivedAt: receivedAt)
    }

    public mutating func events(
        from payload: ClaudeCodeHookPayload,
        locator: SessionLocator? = nil,
        receivedAt: Date
    ) -> [AgentEvent] {
        var memory = sessions[payload.sessionID] ?? SessionMemory()
        var events: [AgentEvent] = []

        func event(
            _ kind: AgentEventKind,
            turnID: String? = nil,
            toolCallID: String? = nil,
            activity: ActivitySummary? = nil,
            attention: AttentionPayload? = nil
        ) -> AgentEvent {
            AgentEvent(
                sessionID: AgentSessionID(provider: .claudeCode, providerSessionID: payload.sessionID),
                kind: kind,
                occurredAt: receivedAt,
                turnID: turnID,
                toolCallID: toolCallID,
                project: ProjectIdentity(workingDirectory: payload.cwd),
                capabilities: Self.capabilities,
                activity: activity,
                attention: attention,
                locator: locator
            )
        }

        // A refused approval interrupts the turn and sends nothing, so the next
        // prompt or stop is the first evidence it is no longer waiting.
        func resolveMainAgentApprovals() {
            for approval in memory.approvals where !approval.isSubagent {
                events.append(event(.attentionResolved, turnID: approval.turnID, toolCallID: approval.toolCallID))
            }
            memory.approvals.removeAll { !$0.isSubagent }
            memory.openCalls.removeAll { !$0.isSubagent }
        }

        func raiseApproval(for call: ToolCall?, confidence: SignalConfidence) {
            let approval = Approval(
                toolCallID: call?.id,
                turnID: memory.turnID(for: payload.promptID),
                isSubagent: call?.isSubagent ?? payload.isSubagentWork
            )
            if !memory.approvals.contains(approval) {
                memory.approvals.append(approval)
                memory.approvals.removeFirst(max(0, memory.approvals.count - Self.memoryLimit))
            }
            let toolName = payload.toolName ?? call?.name
            let action = toolName.map {
                ProviderAction(
                    toolName: $0,
                    displayDetail: Self.displayLine(Self.requestDetail(payload.toolInput ?? call?.input), limit: 200)
                )
            }
            events.append(
                event(
                    .attentionRequested,
                    turnID: approval.turnID,
                    toolCallID: approval.toolCallID,
                    attention: AttentionPayload(
                        kind: .approval,
                        title: "Approval needed",
                        action: action,
                        confidence: confidence
                    )
                )
            )
        }

        switch payload.event {
        case .sessionStart:
            // Compacting reports a start in the middle of a turn, which must not
            // make a working session look unused.
            if payload.source != "compact" { events.append(event(.sessionStarted)) }

        case .userPromptSubmit:
            resolveMainAgentApprovals()
            if payload.startsSyntheticTurn {
                memory.syntheticTurnID = payload.promptID
            } else {
                memory.humanTurnID = payload.promptID
                memory.syntheticTurnID = nil
            }
            events.append(event(.turnStarted, turnID: memory.turnID(for: payload.promptID)))

        case .preToolUse:
            if let id = payload.toolUseID {
                memory.openCalls.append(
                    ToolCall(id: id, name: payload.toolName, input: payload.toolInput, isSubagent: payload.isSubagentWork)
                )
                memory.openCalls.removeFirst(max(0, memory.openCalls.count - Self.memoryLimit))
            }
            // A subagent's calls would otherwise overwrite the main session's
            // activity row with work the person did not ask to watch.
            if !payload.isSubagentWork {
                events.append(
                    event(
                        .activityStarted,
                        turnID: memory.turnID(for: payload.promptID),
                        toolCallID: payload.toolUseID,
                        activity: ActivitySummary(
                            label: Self.activityLabel(tool: payload.toolName, input: payload.toolInput),
                            startedAt: receivedAt
                        )
                    )
                )
            }

        case .postToolUse:
            if let id = payload.toolUseID {
                memory.openCalls.removeAll { $0.id == id }
                if let index = memory.approvals.firstIndex(where: { $0.toolCallID == id }) {
                    let approval = memory.approvals.remove(at: index)
                    events.append(event(.attentionResolved, turnID: approval.turnID, toolCallID: id))
                }
            }
            if !payload.isSubagentWork {
                events.append(event(.activityFinished, turnID: memory.turnID(for: payload.promptID)))
            }

        case .permissionRequest:
            // The waiting call announced itself first with identical input, and
            // the newest match is the one the dialog is for.
            let call = memory.openCalls.last { $0.name == payload.toolName && $0.input == payload.toolInput }
            raiseApproval(for: call, confidence: .providerConfirmed)

        case .notification:
            // Says a dialog is showing but not which, so it only stands in when
            // no permission request has been seen, and is marked as a guess.
            if payload.notificationType == "permission_prompt", memory.approvals.isEmpty {
                raiseApproval(for: memory.openCalls.last, confidence: .inferred)
            }

        case .stop:
            guard !payload.isSubagentWork else { break }
            resolveMainAgentApprovals()
            // A synthetic turn finishes the person's latest turn rather than
            // announcing a second one. With no such turn seen, it stays silent.
            let isSynthetic = payload.promptID != nil && payload.promptID == memory.syntheticTurnID
            if payload.finishesTurn, !(isSynthetic && memory.humanTurnID == nil) {
                events.append(event(.turnCompleted, turnID: memory.turnID(for: payload.promptID)))
            } else {
                events.append(event(.activityFinished, turnID: memory.turnID(for: payload.promptID)))
            }

        case .sessionEnd:
            // Its prompt id can name a turn that never ran, so none is passed.
            events.append(event(.sessionEnded))

        case .subagentStart, .subagentStop, .preCompact, .postCompact, .unrecognised:
            break
        }

        sessions[payload.sessionID] = payload.event == .sessionEnd ? nil : memory
        return events
    }
}

// MARK: - Session memory

extension ClaudeCodeIngest {
    private struct SessionMemory: Sendable {
        /// The latest turn a person started. Synthetic turns report under it.
        var humanTurnID: String?

        /// Kept until the next prompt, so a repeated stop is still recognised.
        var syntheticTurnID: String?

        /// Calls that have started but not finished, oldest first.
        var openCalls: [ToolCall] = []

        /// Approvals raised and not yet known to be answered.
        var approvals: [Approval] = []

        func turnID(for promptID: String?) -> String? {
            promptID != nil && promptID == syntheticTurnID ? humanTurnID : promptID
        }
    }

    private struct ToolCall: Sendable {
        let id: String
        let name: String?
        let input: JSONValue?
        let isSubagent: Bool
    }

    private struct Approval: Sendable, Equatable {
        let toolCallID: String?
        let turnID: String?
        let isSubagent: Bool
    }
}

// MARK: - Display text

extension ClaudeCodeIngest {
    /// Provider text is shown, never run. This only keeps it to one short line.
    static func displayLine(_ text: String?, limit: Int) -> String? {
        guard let text else { return nil }
        let line = text.split(whereSeparator: \.isNewline)
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespaces)
        guard !line.isEmpty else { return nil }
        return line.count > limit ? String(line.prefix(limit - 1)) + "…" : line
    }

    /// What an approval is for, in the form a person would check before allowing it.
    static func requestDetail(_ input: JSONValue?) -> String? {
        input?["command"]?.stringValue
            ?? input?["file_path"]?.stringValue
            ?? input?["url"]?.stringValue
            ?? input?["pattern"]?.stringValue
    }

    /// A glanceable label such as "Read .gitignore": a file name rather than its
    /// path, and a command's description when the agent wrote one.
    static func activityLabel(tool: String?, input: JSONValue?) -> String {
        let fileName = input?["file_path"]?.stringValue.map { URL(fileURLWithPath: $0).lastPathComponent }
        let detail = input?["description"]?.stringValue ?? fileName ?? requestDetail(input)
        let label = [tool ?? "Tool", detail].compactMap { $0 }.joined(separator: " ")
        return displayLine(label, limit: 80) ?? "Tool"
    }
}
