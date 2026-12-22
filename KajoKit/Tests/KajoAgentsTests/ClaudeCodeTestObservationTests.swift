import Foundation
import KajoAgents
import Testing

@Suite("Claude Code test observation")
struct ClaudeCodeTestObservationTests {
    @Test func raisesOneApprovalThenClearsIt() throws {
        let test = ClaudeCodeTestObservation()
        let now = Date(timeIntervalSince1970: 1_000)
        var ingest = ClaudeCodeIngest()

        func events(_ data: Data, at date: Date) throws -> [AgentEvent] {
            let payload = try JSONDecoder().decode(JSONValue.self, from: data)
            return ingest.events(from: ObservationEnvelope(provider: .claudeCode, payload: payload), receivedAt: date)
        }

        let requested = EventReducer.reduce(try events(test.requestPayload(), at: now), now: now)
        #expect(requested.items.count == 1)
        #expect(requested.items.first?.sessionID == test.sessionID)
        #expect(requested.items.first?.kind == .approval)
        #expect(requested.items.first?.status == .pending)

        let later = now.addingTimeInterval(8)
        let ended = EventReducer.reduce(try events(test.endPayload(), at: later), into: requested, now: later)
        #expect(PriorityResolver.buckets(items: ended.items, sessions: ended.sessions, now: later).isEmpty)
    }
}
