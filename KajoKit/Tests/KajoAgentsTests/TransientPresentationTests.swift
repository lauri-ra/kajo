import Foundation
import Testing
@testable import KajoAgents

private let entrance = TransientPresentation.entranceDuration
private let retreat = TransientPresentation.retreatDuration
private let origin = Date(timeIntervalSince1970: 10_000)
private let sessionID = AgentSessionID(provider: .claudeCode, providerSessionID: "transient")

private struct Rig {
    var state = AgentState()
    var policy = TransientPresentation()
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
        policy.update(snapshot: snapshot, arrivals: snapshot.arrivals(since: before), preferences: preferences, now: now)
    }

    mutating func request(_ kind: AttentionKind = .approval, id: String = "one",
                          confidence: SignalConfidence = .providerConfirmed, expiresIn: TimeInterval? = nil) {
        send(.attentionRequested, id: id, attention: AttentionPayload(kind: kind, title: "untrusted prose",
             confidence: confidence, expiresAt: expiresIn.map { now.addingTimeInterval($0) }))
    }

    mutating func advance(to time: TimeInterval) {
        self.time = time
        policy.update(snapshot: snapshot, preferences: preferences, now: now)
    }
}

@Suite("Transient notification delivery")
struct TransientPresentationTests {
    @Test func idleActivityInferredAndRefreshStayAbsent() {
        var rig = Rig()
        rig.send(.sessionStarted)
        rig.send(.activityStarted, activity: .init(label: "testing", startedAt: rig.now))
        rig.request(.problem, confidence: .inferred)
        rig.advance(to: 30)
        #expect(rig.policy.phase == .absent)
        #expect(!PriorityResolver.buckets(items: rig.state.items, sessions: rig.state.sessions, now: rig.now).isEmpty)
    }

    @Test func holdStartsAfterEntranceAndRetreatPreservesPendingItem() {
        var rig = Rig()
        rig.request()
        #expect(rig.policy.phase == .entering)
        #expect(rig.policy.holdDeadline == nil)
        rig.advance(to: entrance)
        #expect(rig.policy.phase == .notifying)
        #expect(rig.policy.holdDeadline == origin.addingTimeInterval(5 + entrance))
        rig.advance(to: 5 + entrance + 0.01)
        #expect(rig.policy.phase == .exiting)
        rig.advance(to: 5 + entrance + retreat + 0.02)
        #expect(rig.policy.phase == .absent)
        #expect(rig.state.items.first?.status == .pending)
        rig.advance(to: 50)
        #expect(rig.policy.phase == .absent)
    }

    @Test func duplicateAndLowerPriorityArrivalDoNotExtendHold() {
        var rig = Rig()
        rig.request()
        rig.advance(to: entrance)
        let deadline = rig.policy.holdDeadline
        rig.time = 1
        rig.request()
        rig.request(.input, id: "two")
        #expect(rig.policy.holdDeadline == deadline)
        #expect(rig.policy.headline == .attention(headline: "project needs approval", overflow: 1, confidence: .providerConfirmed))
    }

    @Test func secondIdenticalCompletionIsAnArrivalButBurstDoesNotExtend() {
        var rig = Rig()
        rig.send(.turnCompleted)
        rig.advance(to: entrance)
        let firstHeadline = rig.policy.headline
        rig.time = 1
        rig.send(.turnCompleted, id: "two")
        #expect(rig.policy.headline == firstHeadline)
        #expect(rig.policy.holdDeadline == origin.addingTimeInterval(3 + entrance))
        rig.advance(to: 4)
        rig.advance(to: 4.4)
        rig.send(.turnCompleted, id: "three")
        #expect(rig.policy.phase == .entering)
        #expect(rig.policy.headline == firstHeadline)
    }

    @Test func blockedCompletionIsConsumedEvenWhenBlockerResolves() {
        var rig = Rig()
        rig.request()
        rig.advance(to: entrance)
        rig.send(.turnCompleted, id: "finished")
        rig.send(.attentionResolved)
        #expect(rig.policy.phase == .exiting)
        rig.advance(to: 1)
        #expect(rig.policy.phase == .absent)
        #expect(rig.state.items.contains { $0.kind == .readyForReview && $0.status == .pending })
    }

    @Test func completionCannotSummonAnOldBlocker() {
        var rig = Rig()
        rig.request()
        rig.advance(to: 6)
        rig.advance(to: 7)
        rig.send(.turnCompleted, id: "done")
        #expect(rig.policy.phase == .absent)
    }

    @Test func higherPriorityPreemptionGetsItsHoldWithoutEntrance() {
        var rig = Rig()
        rig.send(.turnCompleted)
        rig.advance(to: entrance)
        rig.time = 2
        rig.request(id: "approval")
        #expect(rig.policy.phase == .notifying)
        #expect(rig.policy.leader?.category == .approval)
        #expect(rig.policy.holdDeadline == origin.addingTimeInterval(7))
    }

    @Test func resolvingLeaderUpdatesWithinExistingHold() {
        var rig = Rig()
        rig.request()
        rig.request(.input, id: "two")
        rig.advance(to: entrance)
        rig.time = 1
        rig.send(.attentionResolved)
        #expect(rig.policy.leader?.category == .input)
        #expect(rig.policy.holdDeadline == origin.addingTimeInterval(5 + entrance))
    }

    @Test func preemptedCompletionDoesNotReturnAfterApprovalResolves() {
        var rig = Rig()
        rig.send(.turnCompleted)
        rig.advance(to: entrance)
        rig.time = 1
        rig.request(id: "approval")
        rig.time = 2
        rig.send(.attentionResolved, id: "approval")
        #expect(rig.policy.phase == .exiting)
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
        #expect(rig.policy.phase == .absent)
    }

    @Test func expiryWithoutNewEventRetreats() {
        var rig = Rig()
        rig.request(expiresIn: 1)
        rig.advance(to: entrance)
        rig.advance(to: 1)
        #expect(rig.policy.phase == .exiting)
        #expect(rig.state.items.first?.status == .pending)
    }

    @Test func hoverPausesImmediatelyAndBriefVisitResumesRemainingTime() {
        var rig = Rig()
        rig.request()
        rig.advance(to: entrance)
        rig.policy.setHovered(true, now: origin.addingTimeInterval(1))
        rig.advance(to: 10)
        #expect(rig.policy.phase == .notifying)
        rig.policy.setHovered(false, now: origin.addingTimeInterval(10))
        #expect(rig.policy.holdDeadline == origin.addingTimeInterval(14 + entrance))
        rig.advance(to: 14 + entrance + 0.01)
        #expect(rig.policy.phase == .exiting)
    }

    @Test func openQueueNeverTimesOutOrReplaysInspectedArrivals() {
        var rig = Rig()
        rig.request()
        rig.policy.openQueue(now: rig.now)
        rig.send(.turnCompleted, id: "done")
        rig.advance(to: 100)
        #expect(rig.policy.phase == .expanded)
        rig.policy.closeQueue(now: rig.now)
        rig.advance(to: 101)
        #expect(rig.policy.phase == .absent)
        #expect(rig.state.items.count == 2)
    }

    @Test func recoveryLipHoldsManualPresentationWhileArrivalsUpdateQueue() {
        var rig = Rig()
        rig.policy.showLip(now: rig.now)
        rig.request()
        rig.send(.turnCompleted, id: "done")
        rig.advance(to: 10)
        #expect(rig.policy.phase == .lip)
        #expect(!rig.policy.needsClock)
        #expect(rig.policy.holdDeadline == nil)
        #expect(rig.state.items.count == 2)
        rig.policy.openQueue(now: rig.now)
        rig.advance(to: 100)
        #expect(rig.policy.phase == .expanded)
    }

    @Test func leavingLipRetreatsWithoutReplayingArrivals() {
        var rig = Rig()
        rig.policy.showLip(now: rig.now)
        rig.request()
        rig.policy.closeQueue(now: rig.now)
        #expect(rig.policy.phase == .exiting)
        rig.advance(to: retreat + 0.01)
        #expect(rig.policy.phase == .absent)
        #expect(rig.state.items.first?.status == .pending)
        rig.advance(to: 10)
        #expect(rig.policy.phase == .absent)
    }

    @Test func displayCancellationClearsManualLip() {
        var rig = Rig()
        rig.policy.showLip(now: rig.now)
        rig.policy.cancel()
        #expect(rig.policy.phase == .absent)
        #expect(!rig.policy.needsClock)
    }

    @Test func arrivalDuringRetreatReversesBeforeAbsence() {
        var rig = Rig()
        rig.request()
        rig.advance(to: entrance)
        rig.advance(to: 5 + entrance + 0.01)
        rig.time = 5 + entrance + 0.04
        rig.request(.input, id: "two")
        #expect(rig.policy.phase == .entering)
        rig.advance(to: 5 + 2 * entrance + 0.05)
        #expect(rig.policy.holdDeadline == origin.addingTimeInterval(10 + entrance))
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
        #expect(rig.policy.phase == .exiting)
        rig.time = 10 + entrance + 0.04
        rig.request(id: "urgent")
        #expect(rig.policy.phase == .exiting)
        rig.advance(to: 10 + entrance + retreat + 0.02)
        #expect(rig.policy.phase == .absent)
        rig.advance(to: 10 + entrance + retreat + TransientPresentation.quietDuration + 0.02)
        #expect(rig.policy.phase == .entering)
        #expect(rig.policy.leader?.category == .approval)
    }

    @Test func cancellationDoesNotReplayOldData() {
        var rig = Rig()
        rig.request()
        rig.policy.cancel()
        rig.advance(to: 1)
        #expect(rig.policy.phase == .absent)
    }
}

@Suite("Notification preferences")
struct NotificationPreferencesTests {
    @Test func mutedCategoriesNeverTriggerPreemptOrExtend() {
        var rig = Rig()
        rig.preferences.enabled = [.completion]
        rig.request()
        #expect(rig.policy.phase == .absent)
        rig.send(.turnCompleted)
        rig.advance(to: entrance)
        rig.time = 1
        rig.request(id: "second")
        #expect(rig.policy.leader?.category == .completion)
        #expect(rig.policy.holdDeadline == origin.addingTimeInterval(3 + entrance))
        #expect(rig.state.items.count == 3)
    }

    @Test func customCompletionFirstOrderDoesNotChangeQueueOrBlockedOverflow() {
        var rig = Rig()
        rig.preferences.order = [.completion, .input, .approval]
        rig.request()
        rig.advance(to: entrance)
        rig.time = 1
        rig.send(.turnCompleted)
        #expect(rig.policy.leader?.category == .completion)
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
        #expect(rig.policy.phase == .absent)
        rig.request(id: "new")
        rig.advance(to: 1 + entrance)
        let deadline = rig.policy.holdDeadline
        rig.preferences.duration = 30
        rig.preferences.order.reverse()
        rig.advance(to: 2)
        #expect(rig.policy.holdDeadline == deadline)
    }

    @Test func overridesAreReadableDurationAndAllMutedRetainsManualQueue() {
        var rig = Rig()
        rig.preferences.overrides[.approval] = 15
        rig.request()
        rig.advance(to: entrance)
        #expect(rig.policy.holdDeadline == origin.addingTimeInterval(15 + entrance))
        rig.policy.openQueue(now: rig.now)
        rig.preferences.enabled = []
        rig.advance(to: 100)
        #expect(rig.policy.phase == .expanded)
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
        #expect(rig.policy.phase == .absent)
        rig.send(.activityStarted, activity: .init(label: "build", startedAt: rig.now))
        #expect(rig.policy.phase == .entering)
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
