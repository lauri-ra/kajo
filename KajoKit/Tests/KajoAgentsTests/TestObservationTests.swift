import Foundation
import KajoAgents
import Testing

@Suite("Test observation")
struct TestObservationTests {
    @Test(arguments: AgentProvider.allCases) func raisesOneApprovalThenClearsIt(provider: AgentProvider) throws {
        let test = TestObservation(provider: provider)
        let now = Date(timeIntervalSince1970: 1_000)
        var ingest = AgentIngest()

        func events(_ data: Data, at date: Date) throws -> [AgentEvent] {
            let payload = try JSONDecoder().decode(JSONValue.self, from: data)
            return ingest.events(from: ObservationEnvelope(provider: provider, payload: payload), receivedAt: date)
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
