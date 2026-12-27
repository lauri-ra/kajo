import Foundation
import KajoAgents
import Testing

@Suite("Counting agents at work")
struct AgentTallyTests {
    private let now = Date(timeIntervalSince1970: 1_700_000_000)

    private func session(_ name: String, _ phase: SessionPhase = .running) -> AgentSession {
        AgentSession(id: AgentSessionID(provider: .claudeCode, providerSessionID: name), phase: phase,
                     project: ProjectIdentity(label: name), startedAt: now, lastActivityAt: now)
    }

    private func row(_ kind: AttentionKind, _ session: AgentSession, _ name: String = "a") -> AttentionRow {
        AttentionRow(item: AttentionItem(
            id: AttentionItem.makeID(sessionID: session.id, kind: kind, discriminator: name), sessionID: session.id,
            kind: kind, status: .pending, createdAt: now, expiresAt: nil, title: "", action: nil,
            confidence: .providerConfirmed), projectName: "")
    }

    @Test func countsWorkingAgents() {
        let tally = AgentTally([.background([session("a"), session("b"), session("c", .unknown)])])
        #expect(tally.count == 2)
        #expect(!tally.needsYou)
        #expect(AgentTally().count == 0)
    }

    @Test func anAgentWithSeveralRequestsCountsOnce() {
        let a = session("a"), b = session("b")
        let tally = AgentTally([.needsYou([row(.approval, a), row(.input, a, "b")]), .background([a, b])])
        #expect(tally.count == 2)
        #expect(tally.needsYou)
    }

    @Test func aFailedAgentIsNotAtWork() {
        let tally = AgentTally([.problems([row(.problem, session("a", .idle))])])
        #expect(tally.count == 0)
        #expect(!tally.needsYou)
    }
}
