import Foundation
import KajoAgents
import KajoIsland
import Testing

private let entrance = IslandMotion.standard.entrance
private let retreat = IslandMotion.standard.retreat
private let origin = Date(timeIntervalSince1970: 10_000)
private let sessionID = AgentSessionID(provider: .claudeCode, providerSessionID: "transient")
private let agents = ActivityID(rawValue: "agents")

/// Agent events all the way to the island, wired the way the app does it.
private struct Rig {
    var state = AgentState()
    var nominator = AgentAlertNominator()
    var island = {
        var island = IslandPresentation()
        island.setExpanded(ExpandedContent(size: .zero, hasContent: true, expandsWhenIdle: true), for: agents, now: origin)
        return island
    }()
    var alert: AgentAlert?
    var preferences = NotificationPreferences.defaults
    var time: TimeInterval = 0
    var now: Date { origin.addingTimeInterval(time) }
    var snapshot: NotificationSnapshot { NotificationSnapshot(state: state, now: now) }

    mutating func send(_ kind: AgentEventKind, id: String = "one", attention: AttentionPayload? = nil,
                       activity: ActivitySummary? = nil) {
        let before = snapshot
        state = EventReducer.apply(AgentEvent(sessionID: sessionID, kind: kind, occurredAt: now,
            turnID: id, toolCallID: id, project: ProjectIdentity(workingDirectory: "/work/project"),
            activity: activity, attention: attention), to: state, now: now)
        refresh(arrivals: snapshot.arrivals(since: before))
    }

    mutating func request(_ kind: AttentionKind = .approval, id: String = "one",
                          confidence: SignalConfidence = .providerConfirmed, expiresIn: TimeInterval? = nil) {
        send(.attentionRequested, id: id, attention: AttentionPayload(kind: kind, title: "untrusted prose",
             confidence: confidence, expiresAt: expiresIn.map { now.addingTimeInterval($0) }))
    }

    mutating func advance(to time: TimeInterval) {
        self.time = time
        refresh()
    }

    mutating func refresh(arrivals: Set<String> = []) {
        island.advance(to: now)
        switch nominator.update(snapshot: snapshot, arrivals: arrivals, preferences: preferences,
                                isLive: island.hasAlert(from: agents), now: now) {
        case .arrive(let next):
            alert = next
            island.arrive(Self.islandAlert(next), from: agents, now: now)
        case .update(let next):
            alert = next
            island.update(Self.islandAlert(next), from: agents, now: now)
        case .withdraw:
            island.withdrawAlert(from: agents, now: now)
        case nil:
            break
        }
    }

    private static func islandAlert(_ alert: AgentAlert) -> IslandAlert {
        IslandAlert(id: alert.id, urgency: alert.isUrgent ? .urgent : .passive, rank: alert.rank,
                    hold: alert.hold, expiresAt: alert.expiresAt, expandsOnHover: alert.isListed, layout: .belowNotch(width: 280, height: 24))
    }
}

@Suite("Agent alerts on the island")
struct AgentAlertTests {
    /// Hovering opens the list, which leaves completions out, so it would replace
    /// the very thing being pointed at.
    @Test func aCompletionStaysUnderThePointerWhileAnApprovalOpensTheList() {
        var rig = Rig()
        #expect(rig.island.hoverTarget == agents)
        rig.send(.turnCompleted)
        #expect(rig.alert?.sessionID == sessionID)
        #expect(rig.island.hoverTarget == nil)
        rig.request(id: "two")
        #expect(rig.alert?.sessionID == sessionID)
        #expect(rig.island.hoverTarget == agents)
    }

    @Test func idleActivityInferredAndRefreshStayAbsent() {
        var rig = Rig()
        rig.send(.sessionStarted)
        rig.send(.activityStarted, activity: .init(label: "testing", startedAt: rig.now))
        rig.request(.problem, confidence: .inferred)
        rig.advance(to: 30)
        #expect(rig.island.phase == .absent)
        #expect(!PriorityResolver.buckets(items: rig.state.items, sessions: rig.state.sessions, now: rig.now).isEmpty)
    }

    @Test func holdStartsAfterEntranceAndRetreatPreservesPendingItem() {
        var rig = Rig()
        rig.request()
        #expect(rig.island.phase == .entering)
        #expect(rig.island.holdDeadline == nil)
        rig.advance(to: entrance)
        #expect(rig.island.phase == .compact)
        #expect(rig.island.holdDeadline == origin.addingTimeInterval(5 + entrance))
        rig.advance(to: 5 + entrance + 0.01)
        #expect(rig.island.phase == .exiting)
        rig.advance(to: 5 + entrance + retreat + 0.02)
        #expect(rig.island.phase == .absent)
        #expect(rig.state.items.first?.status == .pending)
        rig.advance(to: 50)
        #expect(rig.island.phase == .absent)
    }

    @Test func duplicateAndLowerPriorityArrivalDoNotExtendHold() {
        var rig = Rig()
        rig.request()
        rig.advance(to: entrance)
        let deadline = rig.island.holdDeadline
        rig.time = 1
        rig.request()
        rig.request(.input, id: "two")
        #expect(rig.island.holdDeadline == deadline)
        #expect(rig.alert?.headline == .attention(headline: "project needs approval", overflow: 1, confidence: .providerConfirmed))
    }

    @Test func secondIdenticalCompletionIsAnArrivalButBurstDoesNotExtend() {
        var rig = Rig()
        rig.send(.turnCompleted)
        rig.advance(to: entrance)
        let firstHeadline = rig.alert?.headline
        rig.time = 1
        rig.send(.turnCompleted, id: "two")
        #expect(rig.alert?.headline == firstHeadline)
        #expect(rig.island.holdDeadline == origin.addingTimeInterval(3 + entrance))
        rig.advance(to: 4)
        rig.advance(to: 4.4)
        rig.send(.turnCompleted, id: "three")
        #expect(rig.island.phase == .entering)
        #expect(rig.alert?.headline == firstHeadline)
    }

    @Test func blockedCompletionIsConsumedEvenWhenBlockerResolves() {
        var rig = Rig()
        rig.request()
        rig.advance(to: entrance)
        rig.send(.turnCompleted, id: "finished")
        rig.send(.attentionResolved)
        #expect(rig.island.phase == .exiting)
        rig.advance(to: 1)
        #expect(rig.island.phase == .absent)
        #expect(rig.state.items.contains { $0.kind == .readyForReview && $0.status == .pending })
    }

    @Test func completionCannotSummonAnOldBlocker() {
        var rig = Rig()
        rig.request()
        rig.advance(to: 6)
        rig.advance(to: 7)
        rig.send(.turnCompleted, id: "done")
        #expect(rig.island.phase == .absent)
    }

    @Test func higherPriorityPreemptionGetsItsHoldWithoutEntrance() {
        var rig = Rig()
        rig.send(.turnCompleted)
        rig.advance(to: entrance)
        rig.time = 2
        rig.request(id: "approval")
        #expect(rig.island.phase == .compact)
        #expect(rig.alert?.category == .approval)
        #expect(rig.island.holdDeadline == origin.addingTimeInterval(7))
    }

    @Test func resolvingLeaderUpdatesWithinExistingHold() {
        var rig = Rig()
        rig.request()
        rig.request(.input, id: "two")
        rig.advance(to: entrance)
        rig.time = 1
        rig.send(.attentionResolved)
        #expect(rig.alert?.category == .input)
        #expect(rig.island.holdDeadline == origin.addingTimeInterval(5 + entrance))
    }

    @Test func preemptedCompletionDoesNotReturnAfterApprovalResolves() {
        var rig = Rig()
        rig.send(.turnCompleted)
        rig.advance(to: entrance)
        rig.time = 1
        rig.request(id: "approval")
        rig.time = 2
        rig.send(.attentionResolved, id: "approval")
        #expect(rig.island.phase == .exiting)
    }

    @Test func mutingDuringQuietIntervalConsumesQueuedArrivals() {
        var rig = Rig()
        rig.request()
        rig.advance(to: entrance)
        rig.advance(to: 5 + entrance + 0.01)
        rig.time = 5 + entrance + 0.04
        rig.request(id: "two")
        rig.advance(to: 5 + 2 * entrance + 0.05)
        rig.advance(to: 10 + entrance + 0.01)
        rig.time = 10 + entrance + 0.04
        rig.request(id: "three")
        rig.preferences.enabled = []
        rig.advance(to: 11)
        rig.preferences = .defaults
        rig.advance(to: 13)
        #expect(rig.island.phase == .absent)
    }

    @Test func expiryWithoutNewEventRetreats() {
        var rig = Rig()
        rig.request(expiresIn: 1)
        rig.advance(to: entrance)
        rig.advance(to: 1)
        #expect(rig.island.phase == .exiting)
        #expect(rig.state.items.first?.status == .pending)
    }

    @Test func hoverPausesImmediatelyAndBriefVisitResumesRemainingTime() {
        var rig = Rig()
        rig.request()
        rig.advance(to: entrance)
        rig.island.setHovered(true, now: origin.addingTimeInterval(1))
        rig.advance(to: 10)
        #expect(rig.island.phase == .compact)
        rig.island.setHovered(false, now: origin.addingTimeInterval(10))
        #expect(rig.island.holdDeadline == origin.addingTimeInterval(14 + entrance))
        rig.advance(to: 14 + entrance + 0.01)
        #expect(rig.island.phase == .exiting)
    }

    @Test func openQueueNeverTimesOutOrReplaysInspectedArrivals() {
        var rig = Rig()
        rig.request()
        rig.island.expand(agents, now: rig.now)
        rig.send(.turnCompleted, id: "done")
        rig.advance(to: 100)
        #expect(rig.island.phase == .expanded)
        rig.island.close(now: rig.now)
        rig.advance(to: 101)
        #expect(rig.island.phase == .absent)
        #expect(rig.state.items.count == 2)
    }

    @Test func recoveryPeekHoldsManualPresentationWhileArrivalsUpdateQueue() {
        var rig = Rig()
        rig.island.showPeek(now: rig.now)
        rig.request()
        rig.send(.turnCompleted, id: "done")
        rig.advance(to: 10)
        #expect(rig.island.phase == .peek)
        #expect(rig.island.nextDeadline(after: rig.now) == nil)
        #expect(rig.island.holdDeadline == nil)
        #expect(rig.state.items.count == 2)
        rig.island.expand(agents, now: rig.now)
        rig.advance(to: 100)
        #expect(rig.island.phase == .expanded)
    }

    @Test func leavingPeekRetreatsWithoutReplayingArrivals() {
        var rig = Rig()
        rig.island.showPeek(now: rig.now)
        rig.request()
        rig.island.close(now: rig.now)
        #expect(rig.island.phase == .exiting)
        rig.advance(to: retreat + 0.01)
        #expect(rig.island.phase == .absent)
        #expect(rig.state.items.first?.status == .pending)
        rig.advance(to: 10)
        #expect(rig.island.phase == .absent)
    }

    @Test func displayCancellationClearsManualPeek() {
        var rig = Rig()
        rig.island.showPeek(now: rig.now)
        rig.island.cancel(now: rig.now)
        #expect(rig.island.phase == .absent)
        #expect(rig.island.nextDeadline(after: rig.now) == nil)
    }

    @Test func arrivalDuringRetreatReversesBeforeAbsence() {
        var rig = Rig()
        rig.request()
        rig.advance(to: entrance)
        rig.advance(to: 5 + entrance + 0.01)
        rig.time = 5 + entrance + 0.04
        rig.request(.input, id: "two")
        #expect(rig.island.phase == .entering)
        rig.advance(to: 5 + 2 * entrance + 0.05)
        #expect(rig.island.holdDeadline == origin.addingTimeInterval(10 + entrance))
    }

    @Test func continuousCapRetreatsThenCoalescesQuietInterval() {
        var rig = Rig()
        rig.request(.input)
        rig.advance(to: entrance)
        rig.advance(to: 5 + entrance + 0.01)
        rig.time = 5 + entrance + 0.04
        rig.request(.input, id: "two")
        rig.advance(to: 5 + 2 * entrance + 0.05)
        rig.advance(to: 10 + entrance + 0.01)
        #expect(rig.island.phase == .exiting)
        rig.time = 10 + entrance + 0.04
        rig.request(id: "urgent")
        #expect(rig.island.phase == .exiting)
        rig.advance(to: 10 + entrance + retreat + 0.02)
        #expect(rig.island.phase == .absent)
        rig.advance(to: 10 + entrance + retreat + IslandPresentation.quietDuration + 0.02)
        #expect(rig.island.phase == .entering)
        #expect(rig.alert?.category == .approval)
    }

    @Test func cancellationDoesNotReplayOldData() {
        var rig = Rig()
        rig.request()
        rig.island.cancel(now: rig.now)
        rig.advance(to: 1)
        #expect(rig.island.phase == .absent)
    }
}

@Suite("Notification preferences")
struct NotificationPreferencesTests {
    @Test func mutedCategoriesNeverTriggerPreemptOrExtend() {
        var rig = Rig()
        rig.preferences.enabled = [.completion]
        rig.request()
        #expect(rig.island.phase == .absent)
        rig.send(.turnCompleted)
        rig.advance(to: entrance)
        rig.time = 1
        rig.request(id: "second")
        #expect(rig.alert?.category == .completion)
        #expect(rig.island.holdDeadline == origin.addingTimeInterval(3 + entrance))
        #expect(rig.state.items.count == 3)
    }

    @Test func customCompletionFirstOrderDoesNotChangeQueueOrBlockedOverflow() {
        var rig = Rig()
        rig.preferences.order = [.completion, .input, .approval]
        rig.request()
        rig.advance(to: entrance)
        rig.time = 1
        rig.send(.turnCompleted)
        #expect(rig.alert?.category == .completion)
        let buckets = PriorityResolver.buckets(items: rig.state.items, sessions: rig.state.sessions, now: rig.now)
        #expect(buckets.first?.kind == .needsYou)
        #expect(PriorityResolver.collapsed(items: rig.state.items, sessions: rig.state.sessions, now: rig.now)
            == .attention(headline: "project needs approval", overflow: 0, confidence: .providerConfirmed))
    }

    @Test func editsDoNotReplayBacklogOrRestartHold() {
        var rig = Rig()
        rig.preferences.enabled = []
        rig.request()
        rig.preferences = .defaults
        rig.advance(to: 1)
        #expect(rig.island.phase == .absent)
        rig.request(id: "new")
        rig.advance(to: 1 + entrance)
        let deadline = rig.island.holdDeadline
        rig.preferences.duration = 30
        rig.preferences.order.reverse()
        rig.advance(to: 2)
        #expect(rig.island.holdDeadline == deadline)
    }

    @Test func overridesAreReadableDurationAndAllMutedRetainsManualQueue() {
        var rig = Rig()
        rig.preferences.overrides[.approval] = 15
        rig.request()
        rig.advance(to: entrance)
        #expect(rig.island.holdDeadline == origin.addingTimeInterval(15 + entrance))
        rig.island.expand(agents, now: rig.now)
        rig.preferences.enabled = []
        rig.advance(to: 100)
        #expect(rig.island.phase == .expanded)
        #expect(rig.state.items.count == 1)
    }

    @Test func ordinaryActivityIgnoresRefreshTimestampAndUnchangedLabel() {
        var rig = Rig()
        rig.preferences.enabled = [.activity]
        rig.send(.activityStarted, activity: .init(label: "tests", startedAt: rig.now))
        rig.advance(to: entrance)
        rig.advance(to: 6)
        rig.advance(to: 7)
        rig.send(.activityStarted, activity: .init(label: "tests", startedAt: rig.now))
        #expect(rig.island.phase == .absent)
        rig.send(.activityStarted, activity: .init(label: "build", startedAt: rig.now))
        #expect(rig.island.phase == .entering)
    }

    @Test func settingsRoundTripAndCorruptionFallback() throws {
        var value = NotificationPreferences.defaults
        value.enabled = [.completion]
        value.order.reverse()
        value.overrides[.completion] = 2
        #expect(NotificationPreferences.restored(from: try JSONEncoder().encode(value)) == value)
        #expect(NotificationPreferences.restored(from: Data("broken".utf8)) == .defaults)
        #expect(NotificationPreferences.restored(from: nil) == .defaults)
        value.order = [.completion, .completion]
        value.duration = .infinity
        value.overrides[.completion] = 0
        #expect(value.validated.order.first == .completion)
        #expect(Set(value.validated.order).count == NotificationCategory.allCases.count)
        #expect(value.validated.duration == 5)
        #expect(value.validated.overrides[.completion] == nil)
    }
}
