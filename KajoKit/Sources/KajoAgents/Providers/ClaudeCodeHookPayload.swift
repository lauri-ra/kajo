import Foundation

/// One hook payload as Claude Code writes it to a hook's stdin.
///
/// This mirrors captured payloads rather than the documented contract, so almost
/// everything is optional: only the session, the transcript path, the working
/// directory and the event name appear on all of them. Unknown keys decode away
/// silently, which is what lets a provider add a field without breaking ingest.
public struct ClaudeCodeHookPayload: Hashable, Sendable, Decodable {
    public let event: Event
    public let sessionID: String
    public let transcriptPath: String
    public let cwd: String

    /// The turn identifier, and the reason several completion signals can be
    /// folded onto one attention item. Absent on `sessionStart`, and on a
    /// `sessionEnd` where no turn ever ran.
    public let promptID: String?

    public let permissionMode: String?

    /// Only `userPromptSubmit` carries this, which is what makes a synthetic
    /// turn recognisable exactly once.
    public let prompt: String?

    public let toolName: String?
    public let toolInput: JSONValue?
    public let toolResponse: JSONValue?

    /// Absent from `permissionRequest`, which is the one place Kajo most needs
    /// it — see `Event.permissionRequest`.
    public let toolUseID: String?

    public let durationMS: Int?

    /// What the approval dialog would offer, so a Kajo approval can present the
    /// same choices rather than inventing its own.
    public let permissionSuggestions: JSONValue?

    public let message: String?
    public let notificationType: String?

    public let stopHookActive: Bool?
    public let lastAssistantMessage: String?

    /// Work still running when the turn stopped. A `stop` with entries here has
    /// not finished, which is why emptiness rather than the event is the signal.
    public let backgroundTasks: [BackgroundTask]?

    /// Present only on a subagent's events, and the only thing separating them
    /// from the main session's.
    public let agentID: String?
    public let agentType: String?
    public let agentTranscriptPath: String?

    public let source: String?
    public let reason: String?

    /// Interactive sessions send this and headless ones do not, so nothing may
    /// depend on it.
    public let model: String?

    // Written out rather than derived with a key-decoding strategy, because
    // `tool_use_id` converts to `toolUseId` and would silently arrive nil.
    private enum CodingKeys: String, CodingKey {
        case event = "hook_event_name"
        case sessionID = "session_id"
        case transcriptPath = "transcript_path"
        case cwd
        case promptID = "prompt_id"
        case permissionMode = "permission_mode"
        case prompt
        case toolName = "tool_name"
        case toolInput = "tool_input"
        case toolResponse = "tool_response"
        case toolUseID = "tool_use_id"
        case durationMS = "duration_ms"
        case permissionSuggestions = "permission_suggestions"
        case message
        case notificationType = "notification_type"
        case stopHookActive = "stop_hook_active"
        case lastAssistantMessage = "last_assistant_message"
        case backgroundTasks = "background_tasks"
        case agentID = "agent_id"
        case agentType = "agent_type"
        case agentTranscriptPath = "agent_transcript_path"
        case source
        case reason
        case model
    }
}

extension ClaudeCodeHookPayload {
    /// Which hook fired.
    ///
    /// The unrecognised case exists so that a provider adding an event, or a
    /// hook Kajo did not register, is ignored rather than failing the decode and
    /// dropping a payload Kajo could otherwise have used.
    public enum Event: Hashable, Sendable {
        case sessionStart
        case sessionEnd
        case userPromptSubmit
        case preToolUse
        case postToolUse

        /// Fires only when an approval dialog is about to appear, and carries no
        /// tool call id. Two approvals in one turn are therefore
        /// indistinguishable from each other in the payload alone.
        case permissionRequest

        case notification
        case stop
        case subagentStop
        case subagentStart
        case preCompact
        case postCompact
        case unrecognised(String)

        public init(hookEventName: String) {
            switch hookEventName {
            case "SessionStart": self = .sessionStart
            case "SessionEnd": self = .sessionEnd
            case "UserPromptSubmit": self = .userPromptSubmit
            case "PreToolUse": self = .preToolUse
            case "PostToolUse": self = .postToolUse
            case "PermissionRequest": self = .permissionRequest
            case "Notification": self = .notification
            case "Stop": self = .stop
            case "SubagentStop": self = .subagentStop
            case "SubagentStart": self = .subagentStart
            case "PreCompact": self = .preCompact
            case "PostCompact": self = .postCompact
            default: self = .unrecognised(hookEventName)
            }
        }
    }

    /// Something a turn launched that outlives the turn's own stop.
    public struct BackgroundTask: Hashable, Sendable, Decodable {
        public let id: String
        public let type: String
        public let status: String
        public let taskDescription: String?
        public let agentType: String?

        private enum CodingKeys: String, CodingKey {
            case id
            case type
            case status
            case taskDescription = "description"
            case agentType = "agent_type"
        }
    }
}

extension ClaudeCodeHookPayload.Event: Decodable {
    public init(from decoder: any Decoder) throws {
        self.init(hookEventName: try decoder.singleValueContainer().decode(String.self))
    }
}

// MARK: - What the payloads actually mean

extension ClaudeCodeHookPayload {

    /// Whether this describes a subagent's work rather than the main session's.
    ///
    /// Subagent events reuse the main session's id *and* its prompt id, so
    /// without this check a subagent's tool calls drive the main session's
    /// activity row and its stop reads as the human's turn finishing.
    public var isSubagentWork: Bool { agentID != nil }

    /// Whether this is the prompt Claude Code injects when a background subagent
    /// finishes.
    ///
    /// It is a real turn to the model but not one a human asked for, so counting
    /// it as a completion announces the same work twice. Only `userPromptSubmit`
    /// carries `prompt`, so the later stop that closes this turn cannot be
    /// recognised from its own payload — whoever ingests these has to remember
    /// the id.
    public var startsSyntheticTurn: Bool {
        event == .userPromptSubmit && (prompt?.hasPrefix("<task-notification>") ?? false)
    }

    /// Whether the human's turn is genuinely over.
    ///
    /// A stop also fires while background subagents are still running, so the
    /// event alone is not enough; announcing "done" then is wrong while the
    /// agent is still working.
    public var finishesTurn: Bool {
        event == .stop && !isSubagentWork && (backgroundTasks ?? []).isEmpty
    }
}
