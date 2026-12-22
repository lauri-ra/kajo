import Foundation
import Testing

import KajoAgents

/// These assert against real captured payloads, so they are the record of what
/// Claude Code actually sends. A failure here most likely means the provider
/// changed its contract rather than that Kajo regressed — check the fixture
/// before changing the code.
@Suite("Claude Code payload decoding")
struct ClaudeCodeHookPayloadTests {

    /// Fixtures are discovered, not listed, so this covers any payload added
    /// later. Several fixtures carry keys the decoder does not declare
    /// (`session_crons`, `effort`), which is also the proof that an unknown field
    /// decodes away instead of failing.
    @Test func everyFixtureDecodesAndCarriesTheAlwaysPresentFields() throws {
        let names = try Fixture.claudeCodeNames()

        // A loader pointed at the wrong directory would otherwise make every
        // other assertion in this suite pass by finding nothing at all.
        #expect(names.count >= 17)

        for name in names {
            let payload = try Fixture.claudeCodePayload(name)
            #expect(!payload.sessionID.isEmpty, "\(name) has no session_id")
            #expect(!payload.transcriptPath.isEmpty, "\(name) has no transcript_path")
            #expect(!payload.cwd.isEmpty, "\(name) has no cwd")
            #expect(payload.event != .unrecognised(name), "\(name) decoded to an unknown event")
        }
    }

    @Test func sessionStartHasNoTurnIdentifier() throws {
        let payload = try Fixture.claudeCodePayload("session-start.json")

        #expect(payload.event == .sessionStart)
        #expect(payload.promptID == nil)
        #expect(payload.permissionMode == nil)
        #expect(payload.source == "startup")
    }

    // MARK: - The approval discriminator

    /// The finding the whole approval path turns on. `AttentionItem` keys an
    /// approval on the tool call so two approvals in one turn stay apart, and
    /// this is the payload that cannot supply it.
    @Test func permissionRequestCarriesNoToolCallIdentifier() throws {
        let approval = try Fixture.claudeCodePayload("permission-request.json")

        #expect(approval.event == .permissionRequest)
        #expect(approval.toolUseID == nil)
        #expect(approval.toolName == "Write")
        #expect(approval.permissionSuggestions != nil)
    }

    /// And the reason it is recoverable rather than lost: the tool call that is
    /// waiting announced itself first, with the same turn and byte-identical
    /// input, so an ingest layer holding one payload of memory can join them.
    @Test func theToolCallIdentifierIsRecoverableFromThePrecedingPreToolUse() throws {
        let request = try Fixture.claudeCodePayload("pre-tool-use-before-permission-request.json")
        let approval = try Fixture.claudeCodePayload("permission-request.json")

        #expect(request.toolUseID != nil)
        #expect(request.sessionID == approval.sessionID)
        #expect(request.promptID == approval.promptID)
        #expect(request.toolName == approval.toolName)
        #expect(request.toolInput == approval.toolInput)
    }

    /// A call waiting on approval never completes, so the pair is the only
    /// evidence it is blocked. Nothing else in the stream says so.
    @Test func aBlockedCallHasNoCompletion() throws {
        let blocked = try Fixture.claudeCodePayload("pre-tool-use-permission-blocked.json")

        #expect(blocked.event == .preToolUse)
        #expect(blocked.toolResponse == nil)
        #expect(blocked.durationMS == nil)
    }

    // MARK: - Telling a subagent's work from the human's

    @Test func subagentEventsReuseTheMainSessionAndTurnIdentifiers() throws {
        let subagent = try Fixture.claudeCodePayload("pre-tool-use-subagent.json")
        let mainSession = try Fixture.claudeCodePayload("stop-with-background-task.json")

        #expect(subagent.sessionID == mainSession.sessionID)
        #expect(subagent.promptID == mainSession.promptID)

        // So only this separates them.
        #expect(subagent.isSubagentWork)
        #expect(!mainSession.isSubagentWork)
        #expect(subagent.agentType == "Explore")
    }

    @Test func aSubagentStoppingIsNotTheTurnFinishing() throws {
        let payload = try Fixture.claudeCodePayload("subagent-stop.json")

        #expect(payload.event == .subagentStop)
        #expect(payload.isSubagentWork)
        #expect(!payload.finishesTurn)
        #expect(payload.agentTranscriptPath != nil)
    }

    // MARK: - When a turn is actually over

    @Test func aStopWithWorkStillRunningDoesNotFinishTheTurn() throws {
        let payload = try Fixture.claudeCodePayload("stop-with-background-task.json")

        #expect(payload.event == .stop)
        #expect(payload.backgroundTasks?.count == 1)
        #expect(payload.backgroundTasks?.first?.status == "running")
        #expect(payload.backgroundTasks?.first?.type == "subagent")
        #expect(!payload.finishesTurn)
    }

    @Test func aStopWithNothingRunningFinishesTheTurn() throws {
        let payload = try Fixture.claudeCodePayload("stop.json")

        #expect(payload.backgroundTasks?.isEmpty == true)
        #expect(payload.finishesTurn)
        #expect(payload.lastAssistantMessage != nil)
    }

    /// One human request produced two turns, so a completion raised per turn
    /// identifier would announce the same work twice.
    @Test func aFinishedSubagentArrivesAsItsOwnTurn() throws {
        let human = try Fixture.claudeCodePayload("user-prompt-submit.json")
        let synthetic = try Fixture.claudeCodePayload("user-prompt-submit-task-notification.json")

        #expect(!human.startsSyntheticTurn)
        #expect(synthetic.startsSyntheticTurn)
        #expect(synthetic.promptID != nil)
        #expect(synthetic.promptID != human.promptID)
    }

    /// The stop that closes a synthetic turn carries no `prompt`, so suppressing
    /// it cannot be done from the stop alone — the id has to be remembered.
    @Test func aStopCannotRevealWhetherItsTurnWasSynthetic() throws {
        let payload = try Fixture.claudeCodePayload("stop.json")

        #expect(payload.prompt == nil)
        #expect(!payload.startsSyntheticTurn)
    }

    // MARK: - Notification and session end

    @Test func notificationSaysSomethingNeedsAttentionButNotWhat() throws {
        let payload = try Fixture.claudeCodePayload("notification-permission-prompt.json")

        #expect(payload.event == .notification)
        #expect(payload.notificationType == "permission_prompt")
        #expect(payload.message == "Claude needs your permission")
        #expect(payload.toolName == nil)
        #expect(payload.toolUseID == nil)
        #expect(payload.permissionMode == nil)
    }

    /// An interactive exit carried a turn identifier that was never the finished
    /// turn's, so it must not be used to close one out.
    @Test func sessionEndReasonsDifferAndItsTurnIdentifierIsUntrustworthy() throws {
        let headless = try Fixture.claudeCodePayload("session-end.json")
        let interactive = try Fixture.claudeCodePayload("session-end-interactive.json")
        let interactiveTurn = try Fixture.claudeCodePayload("permission-request.json")

        #expect(headless.reason == "other")
        #expect(interactive.reason == "prompt_input_exit")
        #expect(interactive.sessionID == interactiveTurn.sessionID)
        #expect(interactive.promptID != interactiveTurn.promptID)
    }

    // MARK: - Fields that come and go

    @Test func theModelIsSentInteractivelyAndNotHeadlessly() throws {
        let headless = try Fixture.claudeCodePayload("session-start.json")
        let interactive = try Fixture.claudeCodePayload("session-start-interactive.json")

        #expect(headless.model == nil)
        #expect(interactive.model == "claude-opus-5[1m]")
    }

    @Test func toolInputIsHeldAsStructureRatherThanText() throws {
        let payload = try Fixture.claudeCodePayload("pre-tool-use.json")

        #expect(payload.toolInput?["file_path"]?.stringValue == "/Users/dev/Personal/kajo/.gitignore")
        #expect(payload.toolUseID == "toolu_01KH8qv61GhqRwjZqHRNYG1L")
    }

    /// A hook Kajo did not register, or an event a later version adds, has to
    /// decode rather than throw — otherwise one unknown payload takes out the
    /// whole stream.
    @Test func anUnknownEventNameStillDecodes() throws {
        let data = Data(
            """
            {"session_id":"s","transcript_path":"t","cwd":"c","hook_event_name":"SomethingNew"}
            """.utf8
        )

        let payload = try JSONDecoder().decode(ClaudeCodeHookPayload.self, from: data)

        #expect(payload.event == .unrecognised("SomethingNew"))
        #expect(payload.promptID == nil)
    }
}
