import Foundation
import Testing

import KajoAgents
import KajoIsland

private let now = Date(timeIntervalSince1970: 1_700_000_000)

private func session(_ id: String = "main", phase: SessionPhase = .running) -> AgentSession {
    AgentSession(
        id: AgentSessionID(provider: .claudeCode, providerSessionID: id),
        phase: phase,
        project: ProjectIdentity(label: id),
        startedAt: now.addingTimeInterval(-600),
        lastActivityAt: now
    )
}

private func item(
    _ id: String,
    kind: AttentionKind = .input,
    confidence: SignalConfidence = .providerConfirmed,
    age: TimeInterval = 60,
    summary: String? = nil,
    expiresAt: Date? = nil
) -> AttentionItem {
    AttentionItem(
        id: AttentionItem.makeID(sessionID: session().id, kind: kind, discriminator: id),
        sessionID: session().id,
        kind: kind,
        createdAt: now.addingTimeInterval(-age),
        expiresAt: expiresAt,
        title: id,
        summary: summary,
        confidence: confidence
    )
}

private func buckets(
    _ items: [AttentionItem] = [],
    sessions: [AgentSession] = [session()],
    at instant: Date = now
) -> [AttentionBucket] {
    PriorityResolver.buckets(items: items, sessions: sessions, now: instant)
}

@Suite("Expanded queue interaction")
struct ExpandedQueueTests {
    @Test func collapsedUpdatesFollowTheLatestQueue() {
        var queue = ExpandedQueue()
        queue.update(buckets: buckets([item("old")]), isExpanded: false)

        let approval = item("new", kind: .approval)
        queue.update(buckets: buckets([approval], sessions: []), isExpanded: false)

        #expect(!queue.isExpanded)
        #expect(queue.sections.map(\.kind) == [.needsYou])
        #expect(queue.sections[0].rows == [.attention(AttentionRow(item: approval, projectName: "Claude · main"))])
        #expect(queue.newItemCount == 0)

        queue.update(buckets: [], isExpanded: false)
        #expect(queue.sections.isEmpty)
    }

    @Test func confidenceAndContentUpdateInPlaceUntilReopening() {
        let older = item("older", kind: .problem, confidence: .inferred, age: 120)
        let newer = item("newer", kind: .problem, confidence: .inferred)
        var queue = ExpandedQueue()
        queue.update(buckets: buckets([newer, older]), isExpanded: true)

        let confirmed = item("newer", kind: .problem, summary: "Tests failed")
        var renamed = session()
        renamed.project = ProjectIdentity(label: "renamed-project")
        renamed.currentActivity = ActivitySummary(label: "Retrying tests", startedAt: now)
        let latest = buckets([older, confirmed], sessions: [renamed])

        // The resolver has a new leader; the open card keeps the original slots.
        #expect(latest[0].attentionRows.map(\.id) == [confirmed.id, older.id])
        queue.update(buckets: latest, isExpanded: true)

        #expect(queue.sections[0].rows.map(\.id) == [.attention(older.id), .attention(confirmed.id)])
        #expect(queue.sections[0].rows[1]
            == .attention(AttentionRow(item: confirmed, projectName: "renamed-project")))
        #expect(queue.sections[1].rows == [.session(renamed)])
        #expect(queue.newItemCount == 0)

        queue.update(buckets: latest, isExpanded: false)
        queue.update(buckets: latest, isExpanded: true)
        #expect(queue.sections[0].rows.map(\.id) == [.attention(confirmed.id), .attention(older.id)])
    }

    @Test func newRowsAndSectionsWaitUntilTheNextOpening() {
        let input = item("input")
        let completion = item("finished", kind: .readyForReview)
        var queue = ExpandedQueue()
        queue.update(buckets: buckets([input, completion]), isExpanded: true)
        let originalSections = queue.sections

        let approval = item("approval", kind: .approval)
        let problem = item("failure", kind: .problem)
        let latest = buckets([input, completion, approval, problem], sessions: [session(), session("extra")])
        queue.update(buckets: latest, isExpanded: true)

        #expect(queue.sections == originalSections)
        #expect(queue.newItemCount == 3)

        queue.update(buckets: latest, isExpanded: false)
        queue.update(buckets: latest, isExpanded: true)

        #expect(queue.sections.map(\.kind) == [.needsYou, .problems, .readyForReview, .background])
        #expect(queue.sections[0].rows.map(\.id) == [.attention(approval.id), .attention(input.id)])
        #expect(queue.sections[1].rows.map(\.id) == [.attention(problem.id)])
        #expect(queue.sections[3].rows.count == 2)
        #expect(queue.newItemCount == 0)
    }

    @Test(arguments: [AttentionStatus.handled, .expired, .dismissed])
    func removedRequestsLeaveSlotsWithoutKeepingObsoleteContent(_ status: AttentionStatus) {
        var request = item("older", age: 120, summary: "Sensitive command")
        let remaining = item("newer")
        var queue = ExpandedQueue()
        queue.update(buckets: buckets([request, remaining]), isExpanded: true)

        request.status = status
        let latest = buckets([request, remaining])
        queue.update(buckets: latest, isExpanded: true)

        #expect(queue.sections[0].rows == [
            .removed(id: .attention(request.id), projectName: "main"),
            .attention(AttentionRow(item: remaining, projectName: "main")),
        ])
        #expect(queue.sections[1].rows == [.session(session())])
        #expect(queue.newItemCount == 0)

        queue.update(buckets: latest, isExpanded: false)
        queue.update(buckets: latest, isExpanded: true)
        #expect(queue.sections[0].rows.map(\.id) == [.attention(remaining.id)])
    }

    @Test func expiryKeepsTheSectionHeightUntilClosing() {
        let request = item("expires", expiresAt: now.addingTimeInterval(10))
        var queue = ExpandedQueue()
        queue.update(buckets: buckets([request]), isExpanded: true)

        let latest = buckets([request], at: now.addingTimeInterval(10))
        queue.update(buckets: latest, isExpanded: true)

        #expect(queue.sections.map(\.kind) == [.needsYou, .background])
        #expect(queue.sections[0].rows == [.removed(id: .attention(request.id), projectName: "main")])
        #expect(queue.sections[1].rows == [.session(session())])

        queue.update(buckets: latest, isExpanded: false)
        #expect(queue.sections.map(\.kind) == [.background])
    }

    @Test(arguments: [SessionPhase.ended, .stale])
    func aSessionLeavingAndReturningReusesItsSlot(_ absentPhase: SessionPhase) {
        let first = session("first")
        let second = session("second")
        var queue = ExpandedQueue()
        queue.update(buckets: buckets(sessions: [first, second]), isExpanded: true)

        var absent = first
        absent.phase = absentPhase
        queue.update(buckets: buckets(sessions: [absent, second]), isExpanded: true)

        #expect(queue.sections[0].rows == [
            .removed(id: .session(first.id), projectName: "first"), .session(second),
        ])

        var resumed = first
        resumed.phase = .idle
        queue.update(buckets: buckets(sessions: [resumed, second]), isExpanded: true)
        #expect(queue.sections[0].rows == [.session(resumed), .session(second)])
        #expect(queue.newItemCount == 0)
    }

    @Test func deferredCountTracksOnlyItemsStillInTheQueue() {
        var queue = ExpandedQueue()
        queue.update(buckets: [], isExpanded: true)

        let request = item("new")
        queue.update(buckets: buckets([request]), isExpanded: true)
        #expect(queue.sections.isEmpty)
        #expect(queue.newItemCount == 2)

        // Repeated refreshes do not count the same arrival again.
        queue.update(buckets: buckets([request]), isExpanded: true)
        #expect(queue.newItemCount == 2)

        queue.update(buckets: buckets(), isExpanded: true)
        #expect(queue.newItemCount == 1)
        queue.update(buckets: [], isExpanded: true)
        #expect(queue.newItemCount == 0)
        #expect(queue.sections.isEmpty)
    }

    @Test func aBriefPointerDepartureKeepsTheSameInteraction() {
        let input = item("input")
        let initial = buckets([input])
        let approval = item("approval", kind: .approval)
        let latest = buckets([input, approval])
        var hover = HoverGate()
        var queue = ExpandedQueue()

        hover.update(pointerIsInside: true, now: now)
        let openedAt = now.addingTimeInterval(HoverGate.dwell)
        hover.update(pointerIsInside: true, now: openedAt)
        queue.update(buckets: initial, isExpanded: hover.isOpen)
        let originalSections = queue.sections

        hover.update(pointerIsInside: false, now: openedAt)
        queue.update(buckets: latest, isExpanded: hover.isOpen)
        hover.update(pointerIsInside: true, now: openedAt.addingTimeInterval(HoverGate.grace / 2))
        queue.update(buckets: latest, isExpanded: hover.isOpen)

        #expect(queue.isExpanded)
        #expect(queue.sections == originalSections)
        #expect(queue.newItemCount == 1)
    }
}
