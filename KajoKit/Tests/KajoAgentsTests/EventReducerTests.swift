import Foundation
import Testing

import KajoAgents

// MARK: - Fixtures

private let noon = Date(timeIntervalSince1970: 1_700_000_000)

private func at(_ secondsAfterNoon: TimeInterval) -> Date {
    noon.addingTimeInterval(secondsAfterNoon)
}

private let claude = AgentSessionID(provider: .claudeCode, providerSessionID: "sess-1")
private let codex = AgentSessionID(provider: .codex, providerSessionID: "sess-2")

private func makeEvent(
    _ kind: AgentEventKind,
    at occurredAt: Date = at(-60),
    session: AgentSessionID = claude,
    turnID: String? = "turn-1",
    toolCallID: String? = nil,
    project: ProjectIdentity? = nil,
    activity: ActivitySummary? = nil,
    attention: AttentionPayload? = nil
) -> AgentEvent {
    AgentEvent(
        sessionID: session,
        kind: kind,
        occurredAt: occurredAt,
        turnID: turnID,
        toolCallID: toolCallID,
        project: project,
        activity: activity,
        attention: attention
    )
}

private let approval = AttentionPayload(
    kind: .approval,
    title: "Run database migration?",
    summary: "Applies 3 pending migrations",
    action: ProviderAction(toolName: "Bash", displayDetail: "npm run migrate")
)

// MARK: - The completion collapse

@Suite("EventReducer completion collapse")
struct EventReducerCompletionTests {
    /// The rule the whole reducer exists for. Three provider notifications fire
    /// for one finished turn; three rows would make completions the loudest
    /// thing in a queue designed to be quiet.
    @Test func threeSignalsForOneTurnBecomeOneItem() {
        let signals = (0..<3).map { makeEvent(.turnCompleted, at: at(-60 + Double($0))) }

        let state = EventReducer.reduce(signals, now: noon)

        #expect(state.items.count == 1)
        #expect(state.items.first?.kind == .readyForReview)
    }

    /// Waiting time is measured from the first sighting, so a later duplicate
    /// cannot make a turn look fresher than it is.
    @Test func theFirstSignalSetsTheCreationTime() {
        let signals = [
            makeEvent(.turnCompleted, at: at(-300)),
            makeEvent(.turnCompleted, at: at(-10)),
        ]

        let state = EventReducer.reduce(signals, now: noon)

        #expect(state.items.first?.createdAt == at(-300))
    }

    /// Providers report different amounts on each of the three signals, so a
    /// later one may fill a gap the first left empty.
    @Test func laterSignalsFillGapsWithoutOverwriting() {
        let bare = makeEvent(.turnCompleted, attention: AttentionPayload(kind: .readyForReview, title: "Finished"))
        let detailed = makeEvent(
            .turnCompleted,
            at: at(-50),
            attention: AttentionPayload(kind: .readyForReview, title: "Ignored", summary: "Wrote 4 files")
        )

        let state = EventReducer.reduce([bare, detailed], now: noon)

        #expect(state.items.first?.title == "Finished")
        #expect(state.items.first?.summary == "Wrote 4 files")
    }

    @Test func separateTurnsStayApart() {
        let first = makeEvent(.turnCompleted, turnID: "turn-1")
        let second = makeEvent(.turnCompleted, at: at(-10), turnID: "turn-2")

        let state = EventReducer.reduce([first, second], now: noon)

        #expect(state.items.count == 2)
    }

    /// A provider that reports no turn identifier still must not produce three
    /// rows, so the fallback degrades to one completion per session.
    @Test func missingTurnIdentifiersStillCollapse() {
        let signals = (0..<3).map { makeEvent(.turnCompleted, at: at(-60 + Double($0)), turnID: nil) }

        let state = EventReducer.reduce(signals, now: noon)

        #expect(state.items.count == 1)
    }

    /// A turn can request several tool calls, and each is a separate decision.
    @Test func twoApprovalsInOneTurnStayApart() {
        let first = makeEvent(.attentionRequested, toolCallID: "tc-1", attention: approval)
        let second = makeEvent(.attentionRequested, at: at(-50), toolCallID: "tc-2", attention: approval)

        let state = EventReducer.reduce([first, second], now: noon)

        #expect(state.items.count == 2)
    }
}

// MARK: - Idempotency and ordering

@Suite("EventReducer idempotency and ordering")
struct EventReducerIdempotencyTests {
    /// Hooks can fire twice and a socket can redeliver, so replay must be a
    /// no-op rather than a second row.
    @Test func replayingOneEventChangesNothing() {
        let event = makeEvent(.attentionRequested, toolCallID: "tc-1", attention: approval)

        let once = EventReducer.apply(event, to: AgentState(), now: noon)
        let twice = EventReducer.apply(event, to: once, now: noon)

        #expect(once == twice)
    }

    @Test func replayingAWholeStreamChangesNothing() {
        let stream = [
            makeEvent(.sessionStarted, at: at(-300)),
            makeEvent(.turnStarted, at: at(-280)),
            makeEvent(.attentionRequested, at: at(-260), toolCallID: "tc-1", attention: approval),
            makeEvent(.attentionResolved, at: at(-240), toolCallID: "tc-1"),
            makeEvent(.turnCompleted, at: at(-200)),
        ]

        let once = EventReducer.reduce(stream, now: noon)
        let twice = EventReducer.reduce(stream, into: once, now: noon)

        #expect(once == twice)
    }

    /// A duplicate request arriving after the answer must not put the item back
    /// in the queue and ask the user a question they already settled.
    @Test func aLateDuplicateDoesNotResurrectAResolvedItem() {
        let request = makeEvent(.attentionRequested, at: at(-300), toolCallID: "tc-1", attention: approval)
        let answer = makeEvent(.attentionResolved, at: at(-200), toolCallID: "tc-1")

        let state = EventReducer.reduce([request, answer, request], now: noon)

        #expect(state.items.count == 1)
        #expect(state.items.first?.status == .handled)
    }

    /// Process scheduling can deliver a tool call after the session end it
    /// preceded. An older event cannot be evidence that a session is alive.
    @Test func anOlderEventDoesNotReviveAnEndedSession() {
        let ended = makeEvent(.sessionEnded, at: at(-100))
        let straggler = makeEvent(
            .activityStarted,
            at: at(-200),
            activity: ActivitySummary(label: "running tests", startedAt: at(-200))
        )

        let state = EventReducer.reduce([ended, straggler], now: noon)

        #expect(state.session(claude)?.phase == .ended)
        #expect(state.session(claude)?.currentActivity == nil)
    }

    /// Providers reuse session identifiers across resume, so a genuinely newer
    /// start is not a straggler and must bring the session back.
    @Test func aNewerStartResumesAnEndedSession() {
        let ended = makeEvent(.sessionEnded, at: at(-200))
        let resumed = makeEvent(.sessionStarted, at: at(-100))

        let state = EventReducer.reduce([ended, resumed], now: noon)

        #expect(state.session(claude)?.phase == .starting)
        #expect(state.session(claude)?.endedAt == nil)
    }
}

// MARK: - Sessions

@Suite("EventReducer session lifecycle")
struct EventReducerSessionTests {
    @Test func aTurnWalksThroughItsPhases() {
        var state = EventReducer.apply(makeEvent(.sessionStarted, at: at(-300)), to: AgentState(), now: noon)
        #expect(state.session(claude)?.phase == .starting)

        state = EventReducer.apply(makeEvent(.turnStarted, at: at(-280)), to: state, now: noon)
        #expect(state.session(claude)?.phase == .running)

        state = EventReducer.apply(makeEvent(.turnCompleted, at: at(-200)), to: state, now: noon)
        #expect(state.session(claude)?.phase == .idle)

        state = EventReducer.apply(makeEvent(.sessionEnded, at: at(-100)), to: state, now: noon)
        #expect(state.session(claude)?.phase == .ended)
        #expect(state.session(claude)?.endedAt == at(-100))
    }

    /// Kajo can launch while agents are already running, so a session it never
    /// saw start is real. `unknown` says so rather than inventing a phase.
    @Test func anUnseenSessionIsCreatedAsUnknown() {
        let state = EventReducer.apply(makeEvent(.attentionRequested, attention: approval), to: AgentState(), now: noon)

        #expect(state.session(claude)?.phase == .unknown)
        #expect(state.items.count == 1)
    }

    @Test func activityIsRecordedThenCleared() {
        let working = ActivitySummary(label: "running tests", startedAt: at(-90))
        var state = EventReducer.apply(makeEvent(.activityStarted, at: at(-90), activity: working), to: AgentState(), now: noon)
        #expect(state.session(claude)?.currentActivity == working)

        state = EventReducer.apply(makeEvent(.activityFinished, at: at(-80)), to: state, now: noon)
        #expect(state.session(claude)?.currentActivity == nil)
    }

    /// Liveness asks whether *we* have heard anything recently, which is a fact
    /// about receipt rather than about the provider's clock.
    @Test func lastActivityUsesReceiptTimeNotProviderTime() {
        let state = EventReducer.apply(makeEvent(.turnStarted, at: at(-3600)), to: AgentState(), now: noon)

        #expect(state.session(claude)?.lastActivityAt == noon)
    }

    @Test func projectDetailsArriveWithLaterEvents() {
        let project = ProjectIdentity(repositoryRoot: "/Users/x/code/auth-api", gitBranch: "main")
        var state = EventReducer.apply(makeEvent(.sessionStarted, at: at(-300)), to: AgentState(), now: noon)
        state = EventReducer.apply(makeEvent(.turnStarted, at: at(-280), project: project), to: state, now: noon)

        #expect(state.session(claude)?.project.displayName(for: claude) == "auth-api · main")
    }

    @Test func sessionsFromDifferentProvidersStayApart() {
        let state = EventReducer.reduce(
            [makeEvent(.sessionStarted, session: claude), makeEvent(.sessionStarted, session: codex)],
            now: noon
        )

        #expect(state.sessions.count == 2)
    }
}

// MARK: - Attention resolution

@Suite("EventReducer attention resolution")
struct EventReducerResolutionTests {
    @Test func aNewTurnSettlesEarlierResultsOfThatSessionOnly() {
        let state = EventReducer.reduce([
            makeEvent(.turnCompleted, at: at(-300), turnID: "turn-1"),
            makeEvent(.turnFailed, at: at(-200), turnID: "turn-2"),
            makeEvent(.turnCompleted, at: at(-200), session: codex, turnID: "turn-1"),
            makeEvent(.turnStarted, at: at(-100), turnID: "turn-3"),
        ], now: noon)

        #expect(state.items.filter { $0.status == .pending }.map(\.sessionID) == [codex])
    }

    /// Follow-up work restarts the turn it belongs to, whose result is still new.
    @Test func restartingTheSameTurnKeepsItsResult() {
        let state = EventReducer.reduce([
            makeEvent(.turnCompleted, at: at(-300)),
            makeEvent(.turnStarted, at: at(-200)),
        ], now: noon)

        #expect(state.items.map(\.status) == [.pending])
    }

    /// Answering in the terminal must clear the island. Without this the queue
    /// keeps advertising a settled question and starts lying.
    @Test func answeringInTheTerminalHandlesTheItem() {
        let request = makeEvent(.attentionRequested, at: at(-300), toolCallID: "tc-1", attention: approval)
        let answer = makeEvent(.attentionResolved, at: at(-200), toolCallID: "tc-1")

        let state = EventReducer.reduce([request, answer], now: noon)

        #expect(state.items.first?.status == .handled)
        #expect(state.items.first?.resolvedAt == noon)
    }

    @Test func resolvingOneToolCallLeavesOthersPending() {
        let first = makeEvent(.attentionRequested, at: at(-300), toolCallID: "tc-1", attention: approval)
        let second = makeEvent(.attentionRequested, at: at(-290), toolCallID: "tc-2", attention: approval)
        let answer = makeEvent(.attentionResolved, at: at(-200), toolCallID: "tc-1")

        let state = EventReducer.reduce([first, second, answer], now: noon)

        #expect(state.items.count(where: { $0.status == .pending }) == 1)
        #expect(state.items.count(where: { $0.status == .handled }) == 1)
    }

    /// A request nobody can answer any more is clutter, but a finished turn is
    /// still worth looking at.
    @Test func endingASessionExpiresItsRequestsButKeepsCompletions() {
        let request = makeEvent(.attentionRequested, at: at(-300), toolCallID: "tc-1", attention: approval)
        let finished = makeEvent(.turnCompleted, at: at(-250))
        let ended = makeEvent(.sessionEnded, at: at(-100))

        let state = EventReducer.reduce([request, finished, ended], now: noon)

        #expect(state.items.first(where: { $0.kind == .approval })?.status == .expired)
        #expect(state.items.first(where: { $0.kind == .readyForReview })?.status == .pending)
    }

    @Test func aFailedTurnBecomesAConfirmedProblem() {
        let failed = makeEvent(
            .turnFailed,
            attention: AttentionPayload(kind: .problem, title: "Command failed while running tests")
        )

        let state = EventReducer.apply(failed, to: AgentState(), now: noon)

        #expect(state.items.first?.kind == .problem)
        #expect(state.items.first?.confidence == .providerConfirmed)
    }

    /// A guess can become a fact when a provider confirms what Kajo suspected,
    /// but a fact must never decay back into a guess.
    @Test func confidenceUpgradesButNeverDowngrades() {
        let guessed = makeEvent(
            .turnFailed,
            at: at(-300),
            attention: AttentionPayload(kind: .problem, title: "Stopped responding", confidence: .inferred)
        )
        let confirmed = makeEvent(
            .turnFailed,
            at: at(-200),
            attention: AttentionPayload(kind: .problem, title: "Ignored", confidence: .providerConfirmed)
        )

        let upgraded = EventReducer.reduce([guessed, confirmed], now: noon)
        let notDowngraded = EventReducer.reduce([confirmed, guessed], now: noon)

        #expect(upgraded.items.first?.confidence == .providerConfirmed)
        #expect(notDowngraded.items.first?.confidence == .providerConfirmed)
    }
}

// MARK: - The whole loop

@Suite("Events reach the island")
struct EventToIslandTests {
    /// Closes the loop the two pure functions exist to form: provider events in,
    /// a collapsed headline out, with no socket and no window involved.
    @Test func aStreamOfEventsProducesTheRightCollapsedHeadline() {
        let project = ProjectIdentity(repositoryRoot: "/Users/x/code/auth-api")
        let stream = [
            makeEvent(.sessionStarted, at: at(-300), project: project),
            makeEvent(.turnStarted, at: at(-280)),
            makeEvent(.attentionRequested, at: at(-72), toolCallID: "tc-1", attention: approval),
        ]

        let state = EventReducer.reduce(stream, now: noon)
        let collapsed = PriorityResolver.collapsed(items: state.items, sessions: state.sessions, now: noon)

        #expect(collapsed == .attention(headline: "auth-api needs approval", overflow: 0, confidence: .providerConfirmed))
    }

    /// The resolved item leaves the queue, and the island falls back to the
    /// ambient count.
    @Test func resolvingTheLastRequestReturnsTheIslandToAmbient() {
        let stream = [
            makeEvent(.sessionStarted, at: at(-300)),
            makeEvent(.turnStarted, at: at(-280)),
            makeEvent(.attentionRequested, at: at(-72), toolCallID: "tc-1", attention: approval),
            makeEvent(.attentionResolved, at: at(-20), toolCallID: "tc-1"),
        ]

        let state = EventReducer.reduce(stream, now: noon)
        let collapsed = PriorityResolver.collapsed(items: state.items, sessions: state.sessions, now: noon)

        #expect(collapsed == .active(count: 1))
    }
}

// MARK: - How long a request lives

@Suite("EventReducer request lifetime")
struct EventReducerLifetimeTests {
    /// The case with no resolution event at all. Refusing an approval is an
    /// interrupt, so the provider goes quiet and the only thing that can clear
    /// the row is the clock.
    @Test func anUnansweredApprovalExpiresOnItsOwn() {
        let raised = at(-60)
        let state = EventReducer.apply(
            makeEvent(.attentionRequested, at: raised, toolCallID: "tc-1", attention: approval),
            to: AgentState(),
            now: noon
        )

        #expect(state.items.first?.expiresAt == raised.addingTimeInterval(EventReducer.requestLifetime))
    }

    /// Waiting starts when the agent blocked, not when Kajo heard about it, so a
    /// slow hook does not extend the wait.
    @Test func theLifetimeRunsFromTheEventNotFromReceipt() {
        let state = EventReducer.apply(
            makeEvent(.attentionRequested, at: at(-300), attention: approval),
            to: AgentState(),
            now: noon
        )

        #expect(state.items.first?.expiresAt == at(300))
    }

    /// A finished turn is worth seeing whenever it is looked at, so it is not on
    /// a timer.
    @Test func aCompletionNeverExpiresOnItsOwn() {
        let state = EventReducer.apply(makeEvent(.turnCompleted), to: AgentState(), now: noon)

        #expect(state.items.first?.expiresAt == nil)
    }

    /// A provider that knows when its own prompt times out beats the guess.
    @Test func aProviderSuppliedDeadlineWins() {
        let supplied = AttentionPayload(kind: .approval, title: "Run it?", expiresAt: at(30))
        let state = EventReducer.apply(
            makeEvent(.attentionRequested, attention: supplied),
            to: AgentState(),
            now: noon
        )

        #expect(state.items.first?.expiresAt == at(30))
    }

    /// The reason the lifetime exists: a declined approval leaves the island
    /// without anyone doing anything.
    @Test func aDeclinedApprovalLeavesTheIslandWithoutAResolution() {
        let stream = [
            makeEvent(.sessionStarted, at: at(-300)),
            makeEvent(.turnStarted, at: at(-280)),
            makeEvent(.attentionRequested, at: at(-60), toolCallID: "tc-1", attention: approval),
        ]
        let state = EventReducer.reduce(stream, now: noon)

        let whileWaiting = PriorityResolver.collapsed(items: state.items, sessions: state.sessions, now: noon)
        let afterwards = PriorityResolver.collapsed(
            items: state.items,
            sessions: state.sessions,
            now: at(-60).addingTimeInterval(EventReducer.requestLifetime + 1)
        )

        #expect(whileWaiting == .attention(headline: "Claude · sess-1 needs approval", overflow: 0, confidence: .providerConfirmed))
        #expect(afterwards == .active(count: 1))
    }
}
