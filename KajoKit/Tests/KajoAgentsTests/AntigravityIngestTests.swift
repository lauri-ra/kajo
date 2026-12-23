import Foundation
import KajoAgents
import Testing

/// Replays what a real Antigravity sent, in the order it sent it.
@Suite struct AntigravityIngestTests {
    private struct Rig {
        var ingest = AgentIngest()
        var state = AgentState()
        var seconds: TimeInterval = 0

        var now: Date { Date(timeIntervalSinceReferenceDate: seconds) }
        var session: AgentSession? { state.sessions.first }
        func pending(_ kind: AttentionKind) -> [AttentionItem] {
            state.items.filter { $0.kind == kind && $0.status == .pending }
        }

        private func message(_ name: String, _ edit: (inout [String: JSONValue]) -> Void) throws -> ObservationEnvelope {
            let url = Fixture.claudeCodeDirectory.deletingLastPathComponent().appending(path: "Antigravity/\(name).json")
            var fields = try JSONDecoder().decode([String: JSONValue].self, from: Data(contentsOf: url))
            edit(&fields)
            return ObservationEnvelope(provider: .antigravity, payload: .object(fields))
        }

        mutating func send(_ names: String..., edit: (inout [String: JSONValue]) -> Void = { _ in }) throws {
            for name in names {
                seconds += 1
                state = EventReducer.reduce(ingest.events(from: try message(name, edit), receivedAt: now), into: state, now: now)
            }
        }

        mutating func call(isWaiting: Bool, edit: (inout [String: JSONValue]) -> Void = { _ in }) throws {
            seconds += 1
            let events = ingest.approval(for: try message("pre-tool-use", edit), isWaiting: isWaiting, at: now)
            state = EventReducer.reduce(events, into: state, now: now)
        }
    }

    private static func inSubagent(_ fields: inout [String: JSONValue]) { fields["conversationId"] = .string("sub") }

    @Test func aTurnIsShownWhileItWorksAndThenAnnounced() throws {
        var rig = Rig()
        try rig.send("session-start", "pre-invocation", "pre-tool-use")
        #expect(rig.session?.phase == .running)
        #expect(rig.session?.currentActivity?.label == "Shell Create one.txt file")
        try rig.send("post-tool-use", "pre-invocation-again")
        #expect(rig.session?.currentActivity == nil)
        #expect(rig.pending(.readyForReview).isEmpty)
        try rig.send("stop")
        #expect(rig.session?.phase == .idle)
        #expect(rig.pending(.readyForReview).count == 1)
    }

    @Test func everyTurnIsAnnounced() throws {
        var rig = Rig()
        try rig.send("pre-invocation", "stop")
        try rig.send("pre-invocation") { $0["initialNumSteps"] = .number(9) }
        try rig.send("stop")
        #expect(rig.state.items.filter { $0.kind == .readyForReview }.count == 2)
    }

    @Test func anApprovalClearsAsSoonAsItIsAnswered() throws {
        var rig = Rig()
        try rig.send("pre-invocation", "pre-tool-use")
        try rig.call(isWaiting: true)
        #expect(rig.pending(.approval).map(\.action?.displayDetail) == ["touch one.txt"])
        try rig.call(isWaiting: false)
        #expect(rig.pending(.approval).isEmpty)
        #expect(rig.session?.phase == .running)
    }

    /// In case the change itself goes unnoticed.
    @Test(arguments: ["post-tool-use", "pre-invocation-again", "stop"])
    func anApprovalNeverOutlivesItsCall(next: String) throws {
        var rig = Rig()
        try rig.send("pre-invocation", "pre-tool-use")
        try rig.call(isWaiting: true)
        try rig.send(next)
        #expect(rig.pending(.approval).isEmpty)
    }

    @Test func aQuestionAsksForInput() throws {
        var rig = Rig()
        try rig.send("pre-invocation")
        try rig.call(isWaiting: true) {
            $0["toolCall"] = .object(["id": .string("q"), "name": .string("ask_question")])
        }
        #expect(rig.pending(.input).count == 1)
        #expect(rig.pending(.approval).isEmpty)
    }

    /// Its work is not the session's, but it can be what the session waits for.
    @Test func onlyTheApprovalsOfASubagentAreShown() throws {
        var rig = Rig()
        try rig.send("pre-invocation", "pre-tool-use")
        let before = rig.session?.currentActivity
        try rig.send("session-start", "pre-invocation", "pre-tool-use", "stop", edit: Self.inSubagent)
        #expect(rig.state.sessions.count == 1)
        #expect(rig.session?.phase == .running)
        #expect(rig.session?.currentActivity == before)
        #expect(rig.state.items.isEmpty)

        try rig.call(isWaiting: true, edit: Self.inSubagent)
        try rig.send("pre-invocation-again")
        #expect(rig.pending(.approval).count == 1)
        try rig.send("stop", edit: Self.inSubagent)
        #expect(rig.pending(.approval).isEmpty)
    }

    @Test func endingsAreToldApart() throws {
        func end(_ edit: (inout [String: JSONValue]) -> Void) throws -> Rig {
            var rig = Rig()
            try rig.send("pre-invocation")
            try rig.send("stop", edit: edit)
            return rig
        }
        let stopped = try end { $0["terminationReason"] = .string("USER_CANCELED") }
        #expect(stopped.session?.phase == .idle)
        #expect(stopped.state.items.isEmpty)
        #expect(try end { $0["terminationReason"] = .string("ERROR") }.pending(.problem).count == 1)
        let busy = try end { $0["fullyIdle"] = .bool(false) }
        #expect(busy.session?.phase == .running)
        #expect(busy.state.items.isEmpty)
    }

    @Test func otherMessagesAreIgnored() {
        var ingest = AgentIngest()
        for payload: JSONValue in [
            .object([:]), .object(["hookEventName": .string("New"), "conversationId": .string("a")]),
        ] {
            #expect(ingest.events(from: ObservationEnvelope(provider: .antigravity, payload: payload), receivedAt: .now).isEmpty)
        }
    }
}
