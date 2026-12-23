import Foundation
import Testing

import KajoAgents

// MARK: - Fixtures

private let receipt = Date(timeIntervalSince1970: 1_700_000_000)

private let lifecycleSession = "610791b5-b68b-43ed-834a-fb65cb8a9d00"
private let lifecycleTurn = "a2914940-b12e-485f-a62e-2e14217e797e"
private let approvalSession = "be9bacb3-d0f2-4ef0-b98f-974a685ae951"
private let approvalTurn = "70b30253-7d56-44f2-a240-87270febe464"
private let approvalToolCall = "toolu_015RE2GyqpHgqmsqFm3QxjqQ"
private let backgroundSession = "dfc350fb-874b-48be-8605-32026d737eaf"
private let backgroundTurn = "2b53f0ac-af23-4201-87f1-d8550939bcad"
private let syntheticTurn = "4c0017e8-fb4f-41c2-9db8-69c03c86d8f0"

private func sessionID(_ id: String) -> AgentSessionID {
    AgentSessionID(provider: .claudeCode, providerSessionID: id)
}

/// A captured payload, with fields changed only for the steps no capture covers.
private func envelope(_ name: String, _ overrides: [String: String] = [:]) throws -> ObservationEnvelope {
    guard case .object(var fields) = try JSONDecoder().decode(JSONValue.self, from: Fixture.data(name)) else {
        throw CocoaError(.fileReadCorruptFile)
    }
    for (key, value) in overrides { fields[key] = .string(value) }
    return ObservationEnvelope(provider: .claudeCode, payload: .object(fields))
}

/// Feeds envelopes a second apart through ingest and the reducer, as the app will.
private func replay(_ envelopes: [ObservationEnvelope]) -> AgentState {
    var ingest = ClaudeCodeIngest()
    var state = AgentState()
    for (offset, envelope) in envelopes.enumerated() {
        let now = receipt.addingTimeInterval(Double(offset))
        state = EventReducer.reduce(ingest.events(from: envelope, receivedAt: now), into: state, now: now)
    }
    return state
}

private func humanPrompt(session: String, turn: String) throws -> ObservationEnvelope {
    try envelope("user-prompt-submit.json", ["session_id": session, "prompt_id": turn])
}

private func syntheticStop(session: String) throws -> ObservationEnvelope {
    try envelope("stop.json", ["session_id": session, "prompt_id": syntheticTurn])
}

// MARK: - Lifecycle

@Suite("Claude Code ingest lifecycle")
struct ClaudeCodeIngestLifecycleTests {

    @Test func aCapturedSessionEndsWithOneCompletion() throws {
        let state = replay([
            try envelope("session-start.json"),
            try envelope("user-prompt-submit.json"),
            try envelope("pre-tool-use.json"),
            try envelope("post-tool-use.json"),
            try envelope("stop.json"),
            try envelope("session-end.json"),
        ])

        let session = try #require(state.session(sessionID(lifecycleSession)))
        #expect(session.phase == .ended)
        #expect(session.currentActivity == nil)
        #expect(session.capabilities == ClaudeCodeIngest.capabilities)
        #expect(session.project.workingDirectory == "/Users/dev/Personal/kajo")

        #expect(state.items.count == 1)
        let completion = try #require(state.items.first)
        #expect(completion.id == AttentionItem.makeID(
            sessionID: sessionID(lifecycleSession), kind: .readyForReview, discriminator: lifecycleTurn
        ))
        #expect(completion.status == .pending)
        #expect(completion.title == "Finished")
    }

    @Test func aToolCallShowsAsShortActivity() throws {
        let state = replay([
            try envelope("user-prompt-submit.json"),
            try envelope("pre-tool-use.json"),
        ])

        let session = try #require(state.session(sessionID(lifecycleSession)))
        #expect(session.phase == .running)
        #expect(session.currentActivity?.label == "Read .gitignore")
    }

    @Test func compactingMidTurnKeepsTheSessionRunning() throws {
        let state = replay([
            try envelope("user-prompt-submit.json"),
            try envelope("session-start.json", ["source": "compact"]),
        ])

        #expect(state.session(sessionID(lifecycleSession))?.phase == .running)
    }

    /// No payload carries a timestamp, so receipt time is the only honest one.
    @Test func everyEventIsStampedWithTheSuppliedReceiptTime() throws {
        var ingest = ClaudeCodeIngest()
        let events = ingest.events(from: try envelope("session-start.json"), receivedAt: receipt)

        #expect(events.map(\.kind) == [.sessionStarted])
        #expect(events.allSatisfy { $0.occurredAt == receipt })
    }

    @Test func aRepeatedStopRaisesOneCompletion() throws {
        let state = replay([
            try envelope("user-prompt-submit.json"),
            try envelope("stop.json"),
            try envelope("stop.json"),
        ])

        #expect(state.items.count == 1)
    }

    @Test func anythingElseYieldsNoEvents() throws {
        var ingest = ClaudeCodeIngest()
        let codex = ObservationEnvelope(provider: .codex, payload: try envelope("stop.json").payload)
        let malformed = ObservationEnvelope(provider: .claudeCode, payload: .object(["hook_event_name": .string("Stop")]))
        let unknown = try envelope("stop.json", ["hook_event_name": "SomethingNew"])

        for envelope in [codex, malformed, unknown, try envelope("subagent-stop.json")] {
            #expect(ingest.events(from: envelope, receivedAt: receipt).isEmpty)
        }
    }
}

// MARK: - Approvals

@Suite("Claude Code ingest approvals")
struct ClaudeCodeIngestApprovalTests {

    /// The approval payload has no tool call id, so it is recovered from the
    /// call that announced itself first; the notification adds no second row.
    @Test func anApprovalIsKeyedOnTheRecoveredToolCall() throws {
        let state = replay([
            try envelope("session-start-interactive.json"),
            try envelope("pre-tool-use-before-permission-request.json"),
            try envelope("permission-request.json"),
            try envelope("notification-permission-prompt.json"),
        ])

        #expect(state.items.count == 1)
        let approval = try #require(state.items.first)
        #expect(approval.id == AttentionItem.makeID(
            sessionID: sessionID(approvalSession), kind: .approval, discriminator: approvalToolCall
        ))
        #expect(approval.status == .pending)
        #expect(approval.confidence == .providerConfirmed)
        #expect(approval.action == ProviderAction(
            toolName: "Write", displayDetail: "/Users/dev/Personal/kajo/hook-capture-scratch.txt"
        ))
    }

    /// Hook order is not guaranteed, so a notification arriving first is a guess
    /// the permission request then confirms, not a second item.
    @Test func aNotificationBeforeThePermissionRequestIsUpgradedInPlace() throws {
        let state = replay([
            try envelope("pre-tool-use-before-permission-request.json"),
            try envelope("notification-permission-prompt.json"),
            try envelope("permission-request.json"),
        ])

        #expect(state.items.count == 1)
        #expect(state.items.first?.confidence == .providerConfirmed)
        #expect(state.items.first?.action?.toolName == "Write")
    }

    @Test func theApprovedCallFinishingResolvesTheApproval() throws {
        let state = replay([
            try envelope("pre-tool-use-before-permission-request.json"),
            try envelope("permission-request.json"),
            try envelope("post-tool-use.json", [
                "session_id": approvalSession, "prompt_id": approvalTurn, "tool_use_id": approvalToolCall,
            ]),
        ])

        #expect(state.items.map(\.status) == [.handled])
    }

    /// A refusal sends nothing at all, so the person's next prompt is the first
    /// sign the approval is no longer waiting.
    @Test func aRefusedApprovalIsResolvedByTheNextPrompt() throws {
        let state = replay([
            try envelope("pre-tool-use-before-permission-request.json"),
            try envelope("permission-request.json"),
            try humanPrompt(session: approvalSession, turn: "next-turn"),
        ])

        #expect(state.items.map(\.status) == [.handled])
    }

    @Test func endingTheSessionRaisesNoCompletion() throws {
        let state = replay([
            try envelope("pre-tool-use-before-permission-request.json"),
            try envelope("permission-request.json"),
            try envelope("session-end-interactive.json"),
        ])

        #expect(state.items.map(\.kind) == [.approval])
        #expect(state.items.map(\.status) == [.expired])
    }
}

// MARK: - Background work and synthetic turns

@Suite("Claude Code ingest background work")
struct ClaudeCodeIngestBackgroundTests {

    /// The captured background run, with the human prompt and the synthetic
    /// turn's stop filled in: one completion, for the person's turn, at the end.
    @Test func backgroundWorkCompletesThePersonsTurnOnce() throws {
        let untilStop = [
            try humanPrompt(session: backgroundSession, turn: backgroundTurn),
            try envelope("pre-tool-use-subagent.json"),
            try envelope("post-tool-use-subagent.json"),
            try envelope("pre-tool-use-permission-blocked.json"),
            try envelope("stop-with-background-task.json"),
        ]

        let whileRunning = replay(untilStop)
        #expect(whileRunning.items.isEmpty)
        #expect(whileRunning.session(sessionID(backgroundSession))?.phase == .running)
        #expect(whileRunning.session(sessionID(backgroundSession))?.currentActivity == nil)

        let finished = replay(untilStop + [
            try envelope("subagent-stop.json"),
            try envelope("user-prompt-submit-task-notification.json"),
            try syntheticStop(session: backgroundSession),
        ])

        #expect(finished.items.count == 1)
        #expect(finished.items.first?.id == AttentionItem.makeID(
            sessionID: sessionID(backgroundSession), kind: .readyForReview, discriminator: backgroundTurn
        ))
        #expect(finished.session(sessionID(backgroundSession))?.phase == .idle)
    }

    @Test func subagentToolCallsDoNotDriveTheActivityRow() throws {
        let state = replay([
            try humanPrompt(session: backgroundSession, turn: backgroundTurn),
            try envelope("pre-tool-use-subagent.json"),
        ])

        #expect(state.session(sessionID(backgroundSession))?.currentActivity == nil)
    }

    /// A background task that outlives an already finished turn must not
    /// announce that turn a second time.
    @Test func aSyntheticTurnAfterAFinishedTurnAddsNothing() throws {
        let state = replay([
            try envelope("user-prompt-submit.json"),
            try envelope("stop.json"),
            try envelope("user-prompt-submit-task-notification.json", ["session_id": lifecycleSession]),
            try syntheticStop(session: lifecycleSession),
        ])

        #expect(state.items.count == 1)
        #expect(state.items.first?.id.hasSuffix(lifecycleTurn) == true)
    }

    /// Kajo launched after the person's turn has nothing to attribute it to, and
    /// a completion keyed on the synthetic turn would be one nobody asked for.
    @Test func aSyntheticTurnWithNoKnownPersonsTurnRaisesNothing() throws {
        let state = replay([
            try envelope("user-prompt-submit-task-notification.json"),
            try syntheticStop(session: backgroundSession),
        ])

        #expect(state.items.isEmpty)
    }
}
