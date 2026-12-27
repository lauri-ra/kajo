import CoreGraphics
import Foundation
import KajoIsland
import Testing

private let origin = Date(timeIntervalSince1970: 10_000)
private let motion = IslandMotion.standard
private let quiet = IslandPresentation.quietDuration
private let pill = CompactLayout.belowNotch(width: 280, height: 24)
private let wings = CompactLayout.besideNotch(sideWidth: 60)

private func at(_ time: TimeInterval) -> Date { origin.addingTimeInterval(time) }

private extension ActivityID {
    static let agents = Self(rawValue: "agents")
    static let music = Self(rawValue: "music")
    static let battery = Self(rawValue: "battery")
    static let volume = Self(rawValue: "volume")
    static let calls = Self(rawValue: "calls")
}

private func approval(_ id: String = "approval", rank: Int = 5, hold: TimeInterval = 5,
                      expires: TimeInterval? = nil) -> IslandAlert {
    IslandAlert(id: id, urgency: .urgent, rank: rank, hold: hold, expiresAt: expires.map(at), layout: pill)
}
private func completion(_ id: String = "done", rank: Int = 1) -> IslandAlert {
    IslandAlert(id: id, urgency: .passive, rank: rank, hold: 3, layout: pill)
}
private let charging = IslandAlert(id: "charging", urgency: .passive, hold: 3, layout: wings)
private let volumeChange = IslandAlert(id: "level", urgency: .passive, hold: 1.5, repeatExtendsHold: true, layout: wings)
private let track = OngoingContent(startedAt: origin, layout: wings)
private let queue = ExpandedContent(size: CGSize(width: 380, height: 100), hasContent: true, expandsWhenIdle: true)
private let player = ExpandedContent(size: CGSize(width: 320, height: 140), hasContent: true)

/// Date arithmetic is not exact, so deadlines are compared to the microsecond.
private func isClose(_ date: Date?, _ time: TimeInterval) -> Bool {
    date.map { abs($0.timeIntervalSince(origin) - time) < 1e-6 } ?? false
}

private struct Rig {
    var island = IslandPresentation()

    var shown: ActivityID? { island.content?.activity }
    var alertID: String? {
        if case .alert(_, let alert) = island.content { alert.id } else { nil }
    }

    mutating func arrive(_ alert: IslandAlert, _ id: ActivityID = .agents, at time: TimeInterval) {
        island.arrive(alert, from: id, now: origin.addingTimeInterval(time))
    }
    mutating func play(_ time: TimeInterval = 0) { island.setOngoing(track, for: .music, now: at(time)) }
    mutating func advance(_ time: TimeInterval) { island.advance(to: at(time)) }
}

@Suite("Island alerts")
struct IslandAlertTests {
    @Test func holdStartsAfterEntranceThenTheIslandHides() {
        var rig = Rig()
        rig.arrive(approval(), at: 0)
        #expect(rig.island.phase == .entering)
        #expect(rig.island.holdDeadline == nil)
        rig.advance(motion.entrance + 0.01)
        #expect(rig.island.phase == .compact)
        #expect(isClose(rig.island.holdDeadline, motion.entrance + 5))
        rig.advance(motion.entrance + 5.01)
        #expect(rig.island.phase == .exiting)
        #expect(rig.alertID == "approval")
        rig.advance(motion.entrance + 5 + motion.retreat + 0.01)
        #expect(rig.island.phase == .absent)
        #expect(rig.island.content == nil)
        #expect(rig.island.nextDeadline(after: at(20)) == nil)
    }

    @Test func repeatsAndWeakerAlertsDoNotExtendTheHold() {
        var rig = Rig()
        rig.arrive(approval(), at: 0)
        rig.advance(1)
        let deadline = rig.island.holdDeadline
        rig.arrive(approval(), at: 1)
        rig.arrive(approval("input", rank: 4), at: 1.1)
        rig.arrive(approval("another"), at: 1.2)
        #expect(rig.alertID == "approval")
        #expect(rig.island.holdDeadline == deadline)
    }

    @Test func anEqualAlertShowsAgainAfterTheFirstIsGone() {
        var rig = Rig()
        rig.arrive(completion(), at: 0)
        rig.advance(10)
        #expect(rig.island.phase == .absent)
        rig.arrive(completion("second"), at: 10)
        #expect(rig.island.phase == .entering)
        #expect(rig.alertID == "second")
    }

    @Test func higherRankReplacesWithinAnActivityAndGetsItsOwnHold() {
        var rig = Rig()
        rig.arrive(completion(), at: 0)
        rig.advance(1)
        rig.arrive(approval(), at: 2)
        #expect(rig.island.phase == .compact)
        #expect(rig.alertID == "approval")
        #expect(isClose(rig.island.holdDeadline, 7))
    }

    @Test func theSameItemCanReturnStronger() {
        var rig = Rig()
        rig.arrive(completion("problem", rank: 1), at: 0)
        rig.advance(1)
        rig.arrive(approval("problem", rank: 3), at: 2)
        #expect(isClose(rig.island.holdDeadline, 7))
    }

    @Test func rankIsNeverComparedBetweenActivities() {
        var rig = Rig()
        rig.arrive(charging, .battery, at: 0)
        rig.advance(1)
        rig.arrive(completion(rank: 99), .agents, at: 1)
        #expect(rig.shown == .battery)
    }

    @Test func urgentReplacesPassiveWhichIsNotReplayed() {
        var rig = Rig()
        rig.arrive(charging, .battery, at: 0)
        rig.advance(1)
        rig.arrive(approval(), at: 1)
        #expect(rig.shown == .agents)
        #expect(isClose(rig.island.holdDeadline, 6))
        rig.island.withdrawAlert(from: .agents, now: at(2))
        #expect(rig.island.phase == .exiting)
        rig.advance(30)
        #expect(rig.island.phase == .absent)
    }

    @Test func aPassiveAlertBehindAnUrgentOneIsDropped() {
        var rig = Rig()
        rig.arrive(approval(), at: 0)
        rig.advance(1)
        rig.arrive(charging, .battery, at: 1)
        #expect(rig.shown == .agents)
        rig.advance(6)
        #expect(rig.shown != .battery)
        rig.advance(10)
        rig.arrive(completion(), at: 10)
        #expect(rig.shown == .agents)
    }

    @Test func anUnseenUrgentAlertTakesItsTurn() {
        var rig = Rig()
        rig.arrive(approval(), at: 0)
        rig.advance(1)
        rig.arrive(approval("ringing"), .calls, at: 1)
        #expect(rig.shown == .agents)
        rig.advance(motion.entrance + 5.01)
        #expect(rig.shown == .calls)
        #expect(rig.island.phase == .compact)
        #expect(isClose(rig.island.holdDeadline, motion.entrance + 10))
    }

    @Test func aLongerNextAlertRaisesTheLimitOnARun() {
        var rig = Rig()
        rig.arrive(approval(), at: 0)
        rig.arrive(approval("ringing", hold: 8), .calls, at: 1)
        rig.advance(motion.entrance + 5.01)
        #expect(rig.shown == .calls)
        #expect(isClose(rig.island.holdDeadline, motion.entrance + 13))
    }

    @Test func userOrderThenAgeDecidesWhoGoesNext() {
        func next(order: [ActivityID]) -> ActivityID? {
            var rig = Rig(island: IslandPresentation(settings: ActivitySettings(order: order)))
            rig.arrive(approval(), at: 0)
            rig.arrive(approval("ringing"), .calls, at: 1)
            rig.arrive(approval("empty"), .battery, at: 2)
            rig.advance(motion.entrance + 5.01)
            return rig.shown
        }
        #expect(next(order: []) == .calls)
        #expect(next(order: [.battery, .calls]) == .battery)
    }

    @Test func updateSwapsTheItemWithinTheSameHold() {
        var rig = Rig()
        rig.arrive(approval(), at: 0)
        rig.advance(1)
        let deadline = rig.island.holdDeadline
        rig.island.update(approval("input", rank: 4), from: .agents, now: at(1))
        #expect(rig.alertID == "input")
        #expect(rig.island.holdDeadline == deadline)
    }

    @Test func updateNeverSummonsTheIsland() {
        var rig = Rig()
        rig.island.update(approval(), from: .agents, now: at(0))
        #expect(rig.island.phase == .absent)
        rig.arrive(approval(), at: 1)
        rig.advance(20)
        rig.island.update(approval(), from: .agents, now: at(20))
        #expect(rig.island.phase == .absent)
    }

    @Test func expiryEndsAnAlertEvenWhileHovered() {
        var rig = Rig()
        rig.arrive(approval(expires: 2), at: 0)
        rig.advance(1)
        rig.island.setHovered(true, now: at(1))
        #expect(rig.island.nextDeadline(after: at(1)) == at(2))
        rig.advance(2)
        #expect(rig.island.phase == .exiting)
        rig.arrive(approval(expires: 2), at: 3)
        #expect(rig.island.phase == .absent)
    }

    @Test func updatingToAnExpiredAlertWithdrawsIt() {
        var rig = Rig()
        rig.arrive(approval(), at: 0)
        rig.island.update(approval(expires: 1), from: .agents, now: at(1))
        #expect(rig.island.phase == .exiting)
    }

    @Test func hoverPausesTheHold() {
        var rig = Rig()
        rig.arrive(approval(), at: 0)
        rig.advance(1)
        rig.island.setHovered(true, now: at(1))
        #expect(rig.island.nextDeadline(after: at(1)) == nil)
        rig.advance(10)
        #expect(rig.island.phase == .compact)
        rig.island.setHovered(false, now: at(10))
        #expect(isClose(rig.island.holdDeadline, 14 + motion.entrance))
    }

    @Test func hoverDuringTheEntranceKeepsTheWholeHold() {
        var rig = Rig()
        rig.arrive(approval(), at: 0)
        rig.island.setHovered(true, now: at(0.1))
        rig.advance(10)
        #expect(rig.island.phase == .compact)
        rig.island.setHovered(false, now: at(10))
        #expect(isClose(rig.island.holdDeadline, 15))
    }

    @Test func aStaleHoverDoesNotPauseTheNextAlert() {
        var rig = Rig()
        rig.island.setExpanded(queue, for: .agents, now: at(0))
        rig.arrive(approval(), at: 0)
        rig.advance(1)
        rig.island.setHovered(true, now: at(1))
        rig.island.expand(.agents, now: at(2))
        rig.island.setHovered(true, now: at(2.5))
        rig.arrive(approval("ringing"), .calls, at: 2.6)
        rig.island.close(now: at(3))
        #expect(rig.shown == .calls)
        rig.advance(8.01)
        #expect(rig.island.phase == .exiting)
    }

    @Test func arrivalDuringARetreatReversesIt() {
        var rig = Rig()
        rig.arrive(approval(), at: 0)
        rig.advance(5.5)
        #expect(rig.island.phase == .exiting)
        rig.arrive(approval("second"), at: 5.6)
        #expect(rig.island.phase == .entering)
        #expect(rig.alertID == "second")
    }
}

@Suite("Island alert bursts")
struct IslandBurstTests {
    @Test func aLongRunPausesThenShowsWhatArrivedMeanwhile() {
        var rig = Rig()
        rig.arrive(approval(), at: 0)
        rig.arrive(approval("second"), at: 5.5)
        let limit = motion.entrance + 10
        rig.advance(limit - 0.01)
        #expect(rig.island.phase == .compact)
        rig.advance(limit + 0.01)
        #expect(rig.island.phase == .exiting)
        rig.arrive(completion(), at: limit + 0.1)
        rig.arrive(approval("third"), at: limit + 0.2)
        #expect(rig.island.phase == .exiting)
        let resumes = limit + motion.retreat + quiet
        rig.advance(resumes - 0.01)
        #expect(rig.island.phase == .absent)
        rig.advance(resumes + 0.01)
        #expect(rig.island.phase == .entering)
        #expect(rig.alertID == "third")
    }

    @Test func aRunCannotGiveTheNextUrgentAlertACutShortTurn() {
        var rig = Rig()
        rig.arrive(approval(), at: 0)
        rig.arrive(approval("ringing"), .calls, at: 1)
        rig.arrive(approval("low"), .battery, at: 2)
        rig.advance(motion.entrance + 9.9)
        #expect(rig.shown == .calls)
        rig.advance(motion.entrance + 10.01)
        #expect(rig.island.phase == .exiting)
        rig.advance(motion.entrance + 10 + motion.retreat + quiet + 0.01)
        #expect(rig.shown == .battery)
    }

    @Test func withdrawingDuringThePauseCancelsTheReturn() {
        var rig = Rig()
        rig.arrive(approval(), at: 0)
        rig.arrive(approval("second"), at: 5.5)
        rig.advance(10.5)
        rig.arrive(approval("third"), at: 10.6)
        rig.island.withdrawAlert(from: .agents, now: at(11))
        #expect(rig.island.nextDeadline(after: at(12)) == nil)
        rig.advance(30)
        #expect(rig.island.phase == .absent)
    }

    @Test func ongoingContentStaysThroughThePause() {
        var rig = Rig()
        rig.play()
        rig.advance(1)
        rig.arrive(approval(), at: 1)
        rig.arrive(approval("second"), at: 6.1)
        rig.advance(11.05)
        #expect(rig.shown == .music)
        #expect(rig.island.phase == .compact)
        rig.arrive(approval("third"), at: 11.1)
        #expect(rig.shown == .music)
        rig.advance(11 + quiet + 0.01)
        #expect(rig.alertID == "third")
    }

    @Test func volumeStaysWhileTheUserKeepsPressing() {
        var rig = Rig()
        for press in 0...20 { rig.arrive(volumeChange, .volume, at: Double(press) * 0.5) }
        #expect(rig.island.phase == .compact)
        #expect(isClose(rig.island.holdDeadline, 11.5))
        rig.advance(11.51)
        #expect(rig.island.phase == .exiting)
        #expect(rig.island.quietUntil == nil)
    }
}

@Suite("Island ongoing content")
struct IslandOngoingTests {
    @Test func musicGivesWayToAnApprovalAndReturns() {
        var rig = Rig()
        rig.play()
        rig.advance(1)
        #expect(rig.shown == .music)
        rig.arrive(approval(), at: 100)
        #expect(rig.shown == .agents)
        #expect(rig.island.phase == .compact)
        #expect(rig.island.content?.layout == pill)
        rig.advance(105)
        #expect(rig.shown == .music)
        #expect(rig.island.phase == .compact)
        #expect(rig.island.content?.layout == wings)
    }

    @Test func settledContentNeedsNoWakeUps() {
        var rig = Rig()
        rig.play()
        rig.advance(1)
        #expect(rig.island.nextDeadline(after: at(1)) == nil)
        let settled = rig.island
        rig.play(2)
        rig.advance(500)
        #expect(rig.island == settled)
    }

    @Test func anAlertDuringTheEntranceStillGetsItsWholeHold() {
        var rig = Rig()
        rig.play()
        rig.arrive(approval(), at: 0.2)
        rig.advance(1)
        #expect(isClose(rig.island.holdDeadline, motion.entrance + 5))
    }

    @Test func endingOngoingContentHidesTheIslandOrShowsTheNext() {
        var rig = Rig()
        rig.play()
        rig.island.setOngoing(OngoingContent(startedAt: at(1), layout: wings), for: .calls, now: at(1))
        #expect(rig.shown == .music)
        rig.island.setOngoing(nil, for: .music, now: at(2))
        #expect(rig.shown == .calls)
        #expect(rig.island.phase == .compact)
        rig.island.setOngoing(nil, for: .calls, now: at(3))
        #expect(rig.island.phase == .exiting)
        rig.play(3.1)
        #expect(rig.island.phase == .entering)
    }

    @Test func musicThatEndsBehindAnAlertDoesNotReturn() {
        var rig = Rig()
        rig.play()
        rig.arrive(approval(), at: 1)
        rig.island.setOngoing(nil, for: .music, now: at(2))
        #expect(rig.shown == .agents)
        rig.advance(6.01)
        #expect(rig.island.phase == .exiting)
    }
}

@Suite("Island settings")
struct IslandSettingsTests {
    @Test func disablingHidesAnActivityAndEnablingReplaysNoAlert() {
        var rig = Rig()
        rig.play()
        rig.arrive(approval(), at: 1)
        rig.island.apply(ActivitySettings(disabled: [.agents]), now: at(2))
        #expect(rig.shown == .music)
        rig.arrive(approval("second"), at: 3)
        #expect(rig.shown == .music)
        rig.island.apply(ActivitySettings(), now: at(4))
        #expect(rig.shown == .music)
    }

    @Test func disablingAnActivityDropsItsWaitingAlert() {
        var rig = Rig()
        rig.arrive(approval(), at: 0)
        rig.arrive(approval("ringing"), .calls, at: 1)
        rig.island.apply(ActivitySettings(disabled: [.calls]), now: at(2))
        rig.advance(motion.entrance + 5.01)
        #expect(rig.island.phase == .exiting)
    }

    @Test func disabledMusicReturnsWhenEnabledBecauseItIsStillPlaying() {
        var rig = Rig(island: IslandPresentation(settings: ActivitySettings(disabled: [.music])))
        rig.play()
        #expect(rig.island.phase == .absent)
        rig.island.apply(ActivitySettings(), now: at(1))
        #expect(rig.shown == .music)
    }

    @Test func reorderingDoesNotRestartAHoldButMovesOngoingContent() {
        var rig = Rig()
        rig.arrive(approval(), at: 0)
        rig.advance(1)
        let deadline = rig.island.holdDeadline
        rig.island.apply(ActivitySettings(order: [.calls, .agents]), now: at(2))
        #expect(rig.island.holdDeadline == deadline)
        rig.advance(10)
        rig.play(10)
        rig.island.setOngoing(OngoingContent(startedAt: at(11), layout: wings), for: .calls, now: at(11))
        #expect(rig.shown == .calls)
    }
}

@Suite("Island expansion")
struct IslandExpansionTests {
    private func ready(music: Bool = false) -> Rig {
        var rig = Rig(island: IslandPresentation(settings: ActivitySettings(order: [.music, .agents])))
        rig.island.setExpanded(queue, for: .agents, now: origin)
        if music {
            rig.island.setExpanded(player, for: .music, now: origin)
            rig.play()
            rig.advance(1)
        }
        return rig
    }

    @Test func hoverOpensWhatIsShowingOrTheFirstIdleActivity() {
        var rig = ready()
        #expect(rig.island.hoverTarget == .agents)
        rig = ready(music: true)
        #expect(rig.island.hoverTarget == .music)
        rig.arrive(volumeChange, .volume, at: 2)
        #expect(rig.island.hoverTarget == nil)
        rig.island.apply(ActivitySettings(disabled: [.agents, .music, .volume]), now: at(3))
        rig.advance(10)
        #expect(rig.island.hoverTarget == nil)
    }

    @Test func openingConsumesTheAlertAndNeverTimesOut() {
        var rig = ready()
        rig.arrive(approval(), at: 0)
        rig.advance(1)
        rig.island.expand(.agents, now: at(1))
        rig.arrive(approval("seen"), at: 2)
        #expect(rig.island.nextDeadline(after: at(2)) == nil)
        rig.advance(100)
        #expect(rig.island.phase == .expanded)
        rig.island.close(now: at(100))
        #expect(rig.island.phase == .exiting)
        rig.advance(110)
        #expect(rig.island.phase == .absent)
    }

    @Test func aMenuActionCanOpenAnotherActivityThanTheOneShowing() {
        var rig = ready(music: true)
        rig.island.expand(.agents, now: at(2))
        #expect(rig.island.expansion?.activity == .agents)
        rig.island.close(now: at(3))
        #expect(rig.shown == .music)
        #expect(rig.island.phase == .compact)
    }

    @Test func anUnseenUrgentAlertWaitsForTheExpandedViewToClose() {
        var rig = ready(music: true)
        rig.island.expand(.music, now: at(2))
        rig.arrive(charging, .battery, at: 3)
        rig.arrive(approval(), at: 3)
        #expect(rig.island.phase == .expanded)
        rig.island.close(now: at(10))
        #expect(rig.shown == .agents)
        #expect(isClose(rig.island.holdDeadline, 15))
        rig.advance(15.01)
        #expect(rig.shown == .music)
    }

    @Test func switchingToAnActivityConsumesItsWaitingAlert() {
        var rig = ready(music: true)
        rig.island.expand(.music, now: at(2))
        rig.arrive(approval(), at: 3)
        #expect(rig.island.switcherActivities == [.music, .agents])
        rig.island.expand(.agents, now: at(4))
        #expect(rig.island.expansion?.activity == .agents)
        rig.island.close(now: at(5))
        #expect(rig.shown == .music)
    }

    @Test func swipingStopsAtEitherEnd() {
        var rig = ready(music: true)
        #expect(rig.island.switchTarget(.next) == nil)
        rig.island.expand(.music, now: at(2))
        #expect(rig.island.switcherActivities == [.music, .agents])
        #expect(rig.island.switchTarget(.next) == .agents)
        #expect(rig.island.switchTarget(.previous) == nil)
        rig.island.expand(.agents, now: at(3))
        #expect(rig.island.switchTarget(.next) == nil)
        #expect(rig.island.switchTarget(.previous) == .music)
    }

    @Test func theSwitcherLeavesOutActivitiesWithNothingToShow() {
        var rig = ready(music: true)
        let empty = ExpandedContent(size: queue.size, hasContent: false, expandsWhenIdle: true)
        rig.island.setExpanded(empty, for: .agents, now: at(2))
        #expect(rig.island.switcherActivities == [.music])
        rig.island.expand(.agents, now: at(3))
        #expect(rig.island.switcherActivities == [.music, .agents])
    }

    @Test func anActivityThatEndsWhileOpenKeepsItsPlace() {
        var rig = ready(music: true)
        rig.island.expand(.music, now: at(2))
        let taller = ExpandedContent(size: CGSize(width: 320, height: 200), hasContent: true)
        rig.island.setExpanded(taller, for: .music, now: at(3))
        #expect(rig.island.expansion?.content == taller)
        rig.island.setOngoing(nil, for: .music, now: at(4))
        rig.island.setExpanded(nil, for: .music, now: at(4))
        #expect(rig.island.phase == .expanded)
        #expect(rig.island.expansion?.hasEnded == true)
        #expect(rig.island.expansion?.content == taller)
        rig.island.close(now: at(5))
        #expect(rig.island.phase == .exiting)
    }

    @Test func activitiesWithoutAnExpandedViewCannotOpen() {
        var rig = ready()
        rig.island.expand(.volume, now: at(0))
        #expect(rig.island.phase == .absent)
    }

    @Test func thePeekHoldsStillAndLeavingItReplaysNothing() {
        var rig = ready()
        rig.island.showPeek(now: at(0))
        rig.arrive(approval(), at: 1)
        rig.advance(10)
        #expect(rig.island.phase == .peek)
        #expect(rig.island.nextDeadline(after: at(10)) == nil)
        rig.island.close(now: at(10))
        #expect(rig.island.phase == .exiting)
        rig.advance(20)
        #expect(rig.island.phase == .absent)
    }

    @Test func thePeekOpensTheIdleActivityAndNeedsOne() {
        var rig = ready()
        rig.island.showPeek(now: at(0))
        #expect(rig.island.hoverTarget == .agents)
        rig.island.expand(.agents, now: at(1))
        #expect(rig.island.phase == .expanded)
        var empty = Rig()
        empty.island.showPeek(now: at(0))
        #expect(empty.island.phase == .absent)
    }

    @Test func musicThatStartsBehindThePeekShowsWhenItCloses() {
        var rig = ready()
        rig.island.showPeek(now: at(0))
        rig.play(1)
        #expect(rig.island.phase == .peek)
        rig.island.close(now: at(2))
        #expect(rig.shown == .music)
    }
}

@Suite("Island timing")
struct IslandTimingTests {
    @Test func cancelDropsAlertsButKeepsOngoingContent() {
        var rig = Rig()
        rig.arrive(approval(), at: 0)
        rig.arrive(approval("ringing"), .calls, at: 0)
        rig.island.cancel(now: at(1))
        #expect(rig.island.phase == .absent)
        #expect(rig.island.nextDeadline(after: at(1)) == nil)
        rig.play(2)
        rig.arrive(approval(), at: 3)
        rig.island.cancel(now: at(4))
        #expect(rig.shown == .music)
        #expect(rig.island.phase == .compact)
        rig.advance(50)
        #expect(rig.shown == .music)
    }

    @Test func movementsWakeForEachPose() {
        var rig = Rig()
        rig.arrive(approval(), at: 0)
        var wakes: [TimeInterval] = []
        var now = origin
        while let next = rig.island.nextDeadline(after: now) {
            wakes.append(next.timeIntervalSince(origin))
            rig.island.advance(to: next)
            now = next
        }
        let end = motion.entrance + 5
        let expected = [motion.widenDelay, motion.contentRevealDelay, motion.entrance,
                        end, end + motion.retreatTravelDelay, end + motion.retreat]
        #expect(wakes.count == expected.count)
        #expect(zip(wakes, expected).allSatisfy { abs($0 - $1) < 1e-6 })
        #expect(rig.island.phase == .absent)
    }

    @Test func reducedMotionHasNoPoses() {
        var rig = Rig(island: IslandPresentation(motion: .reduced))
        rig.arrive(approval(), at: 0)
        #expect(isClose(rig.island.nextDeadline(after: at(0)), IslandMotion.reduced.entrance))
    }

    @Test func aLateWakeUpMatchesPunctualOnes() {
        func scenario() -> Rig {
            var rig = Rig()
            rig.play()
            rig.arrive(approval(), at: 1)
            rig.arrive(approval("ringing"), .calls, at: 2)
            rig.arrive(approval("low"), .battery, at: 3)
            return rig
        }
        var late = scenario(), punctual = scenario()
        late.advance(60)
        var now = at(3)
        while let next = punctual.island.nextDeadline(after: now), next <= at(60) {
            punctual.island.advance(to: next)
            now = next
        }
        punctual.advance(60)
        #expect(late.island == punctual.island)
        #expect(late.shown == .music)
    }
}

@Suite("Island feedback for the user's own actions")
struct IslandFeedbackTests {
    private let key = IslandAlert(id: "key", urgency: .immediate, hold: 1.5, repeatExtendsHold: true, layout: wings)

    @Test func interruptsAnApprovalWhichThenGetsAFullTurn() {
        var rig = Rig()
        rig.arrive(approval(), at: 0)
        rig.advance(motion.entrance + 4)
        rig.arrive(key, .volume, at: motion.entrance + 4)
        #expect(rig.shown == .volume)
        #expect(isClose(rig.island.holdDeadline, motion.entrance + 5.5))
        rig.advance(motion.entrance + 5.6)
        #expect(rig.alertID == "approval")
        #expect(isClose(rig.island.holdDeadline, motion.entrance + 10.5))
    }

    @Test func holdingTheKeyKeepsItOnScreen() {
        var rig = Rig()
        rig.arrive(approval(), at: 0)
        for step in 0..<40 { rig.arrive(key, .volume, at: 1 + Double(step) * 0.2) }
        #expect(rig.shown == .volume)
        rig.advance(8.8 + 1.6)
        #expect(rig.alertID == "approval")
    }

    @Test func doesNotWaitForThePauseBetweenAlerts() {
        var rig = Rig()
        rig.arrive(approval("one"), at: 0)
        rig.arrive(approval("two", rank: 6), at: 4)
        rig.arrive(approval("three", rank: 7), at: 8)
        while rig.island.quietUntil == nil, let next = rig.island.nextDeadline(after: rig.island.phaseStartedAt ?? origin) {
            rig.island.advance(to: next)
        }
        let quietEnd = rig.island.quietUntil
        #expect(quietEnd != nil)
        rig.island.arrive(key, from: .volume, now: (quietEnd ?? origin).addingTimeInterval(-1))
        #expect(rig.shown == .volume)
    }

    @Test func oneActionReplacesAnotherAndTheApprovalStillReturns() {
        var rig = Rig()
        rig.arrive(approval(), at: 0)
        rig.arrive(key, .volume, at: 1)
        rig.arrive(key, .battery, at: 1.5)
        #expect(rig.shown == .battery)
        rig.arrive(key, .volume, at: 2)
        #expect(rig.shown == .volume)
        rig.advance(3.6)
        #expect(rig.alertID == "approval")
    }

    @Test func isNotOfferedBehindAnOpenView() {
        var rig = Rig()
        #expect(rig.island.canShowAlerts)
        rig.island.setExpanded(queue, for: .agents, now: origin)
        rig.island.expand(.agents, now: origin)
        #expect(!rig.island.canShowAlerts)
    }
}

@Suite("Two ongoing activities")
struct IslandBubbleTests {
    private let order = [ActivityID.music, .calls, .battery]

    private func rig(_ ids: [ActivityID] = [.calls, .music]) -> Rig {
        var rig = Rig(island: IslandPresentation(settings: ActivitySettings(order: order)))
        for id in ids { rig.island.setOngoing(track, for: id, now: origin) }
        rig.advance(1)
        return rig
    }

    @Test func theUsersOrderDecidesWhichIsMain() {
        let rig = rig()
        #expect(rig.shown == .music)
        #expect(rig.island.bubble == .calls)
        #expect(rig.island.nextDeadline(after: at(1)) == nil)
    }

    @Test func oneActivityHasNoBubbleAndAThirdWaits() {
        #expect(rig([.music]).island.bubble == nil)
        var three = rig([.battery, .calls, .music])
        #expect(three.island.bubble == .calls)
        three.island.setOngoing(nil, for: .calls, now: at(2))
        #expect(three.island.bubble == .battery)
    }

    @Test func theBubbleAppearsOnceTheIslandHasArrived() {
        var rig = Rig()
        rig.play()
        rig.island.setOngoing(track, for: .calls, now: at(0.1))
        #expect(rig.island.phase == .entering)
        #expect(rig.island.bubble == nil)
        rig.advance(motion.entrance + 0.01)
        #expect(rig.island.bubble != nil)
    }

    @Test func clickingSwapsTheTwoAndBack() {
        var rig = rig()
        rig.island.selectBubble(.calls, now: at(2))
        #expect(rig.shown == .calls)
        #expect(rig.island.bubble == .music)
        rig.island.selectBubble(.music, now: at(3))
        #expect(rig.shown == .music)
        #expect(rig.island.bubble == .calls)
    }

    @Test func aClickOnABubbleThatHasChangedDoesNothing() {
        var rig = rig()
        rig.island.selectBubble(.battery, now: at(2))
        #expect(rig.shown == .music)
    }

    @Test func theChoiceLastsAsLongAsTheActivity() {
        var rig = rig()
        rig.island.selectBubble(.calls, now: at(2))
        rig.island.setOngoing(OngoingContent(startedAt: at(3), layout: wings), for: .calls, now: at(3))
        #expect(rig.shown == .calls)
        rig.island.setOngoing(nil, for: .calls, now: at(4))
        #expect(rig.shown == .music)
        rig.island.setOngoing(track, for: .calls, now: at(5))
        #expect(rig.shown == .music)
    }

    @Test func aNewOrderReplacesTheChoiceButOtherSettingsDoNot() {
        var rig = rig()
        rig.island.selectBubble(.calls, now: at(2))
        rig.island.apply(ActivitySettings(order: order, disabled: [.battery]), now: at(3))
        #expect(rig.shown == .calls)
        rig.island.apply(ActivitySettings(order: [.battery, .music, .calls]), now: at(4))
        #expect(rig.shown == .music)
    }

    @Test func switchingOneOffLeavesTheOther() {
        var rig = rig()
        rig.island.selectBubble(.calls, now: at(2))
        rig.island.apply(ActivitySettings(order: order, disabled: [.calls]), now: at(3))
        #expect(rig.shown == .music)
        #expect(rig.island.bubble == nil)
    }

    @Test func anAlertTakesOverAndBothReturn() {
        var rig = rig()
        rig.island.selectBubble(.calls, now: at(2))
        rig.arrive(approval(), at: 3)
        #expect(rig.shown == .agents)
        #expect(rig.island.bubble == nil)
        rig.advance(8.1)
        #expect(rig.shown == .calls)
        #expect(rig.island.bubble == .music)
    }

    @Test func openingHidesTheBubbleAndClosingBringsItBack() {
        var rig = rig()
        rig.island.setExpanded(player, for: .music, now: at(2))
        rig.island.expand(.music, now: at(2))
        #expect(rig.island.bubble == nil)
        rig.island.close(now: at(3))
        #expect(rig.shown == .music)
        #expect(rig.island.bubble == .calls)
    }

    @Test func aBubbleOnlyActivityNeverBringsUpTheIsland() {
        var rig = rig([])
        rig.island.setBubble(true, for: .agents, now: at(2))
        #expect(rig.island.phase == .absent)
        #expect(rig.island.bubble == nil)
        rig.island.setOngoing(track, for: .music, now: at(3))
        rig.advance(4)
        #expect(rig.shown == .music)
        #expect(rig.island.bubble == .agents)
        rig.island.setOngoing(nil, for: .music, now: at(5))
        #expect(rig.island.bubble == nil)
        #expect(rig.island.phase == .exiting)
    }

    @Test func aBubbleOnlyActivityNeverTakesTheIslandWhateverTheOrder() {
        var rig = rig([.music])
        rig.island.apply(ActivitySettings(order: [.agents, .music, .calls]), now: at(2))
        rig.island.setBubble(true, for: .agents, now: at(2))
        #expect(rig.shown == .music)
        #expect(rig.island.bubble == .agents)
        rig.island.setOngoing(track, for: .calls, now: at(3))
        #expect(rig.island.bubble == .calls)
        rig.island.setOngoing(nil, for: .calls, now: at(4))
        rig.island.apply(ActivitySettings(order: order, disabled: [.agents]), now: at(5))
        #expect(rig.island.bubble == nil)
    }

    @Test func clickingABubbleOnlyActivityOpensIt() {
        var rig = rig([.music])
        rig.island.setBubble(true, for: .agents, now: at(2))
        rig.island.setExpanded(queue, for: .agents, now: at(2))
        rig.island.selectBubble(.agents, now: at(3))
        #expect(rig.island.expansion?.activity == .agents)
        rig.island.close(now: at(4))
        #expect(rig.shown == .music)
        #expect(rig.island.bubble == .agents)
    }
}
