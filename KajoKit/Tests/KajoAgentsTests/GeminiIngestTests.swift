import Foundation
import KajoAgents
import Testing

/// Replays what a real Gemini CLI sent, in the order it sent it.
@Suite struct GeminiIngestTests {
    private struct Rig {
        var ingest = AgentIngest()
        var state = AgentState()
        var seconds: TimeInterval = 0

        var now: Date { Date(timeIntervalSinceReferenceDate: seconds) }
        var session: AgentSession? { state.sessions.first }
        func pending(_ kind: AttentionKind) -> [AttentionItem] {
            state.items.filter { $0.kind == kind && $0.status == .pending }
        }

        mutating func send(_ names: String..., edit: (inout [String: JSONValue]) -> Void = { _ in }) throws {
            for name in names {
                seconds += 1
                let url = Fixture.claudeCodeDirectory.deletingLastPathComponent().appending(path: "Gemini/\(name).json")
                var fields = try JSONDecoder().decode([String: JSONValue].self, from: Data(contentsOf: url))
                edit(&fields)
                let envelope = ObservationEnvelope(provider: .gemini, payload: .object(fields))
                state = EventReducer.reduce(ingest.events(from: envelope, receivedAt: now), into: state, now: now)
            }
        }
    }

    private static func command(_ text: String) -> (inout [String: JSONValue]) -> Void {
        { fields in
            let value = JSONValue.object(["type": .string("exec"), "command": .string(text)])
            fields[fields["details"] == nil ? "tool_input" : "details"] = value
        }
    }

    @Test func anApprovedCallIsShownWhileItWaitsAndThenCleared() throws {
        var rig = Rig()
        try rig.send("session-start", "before-agent", "before-tool")
        #expect(rig.session?.phase == .running)
        #expect(rig.session?.currentActivity?.label == "Shell Create a file")
        try rig.send("notification")
        #expect(rig.pending(.approval).map(\.action?.displayDetail) == ["touch c.txt"])
        try rig.send("after-tool")
        #expect(rig.pending(.approval).isEmpty)
        try rig.send("after-agent")
        #expect(rig.session?.phase == .idle)
        #expect(rig.pending(.readyForReview).count == 1)
    }

    /// Nothing at all follows a refusal.
    @Test func aRefusedCallIsClearedByTheNextPrompt() throws {
        var rig = Rig()
        try rig.send("before-agent", "before-tool", "notification")
        try rig.send("before-agent") { $0["timestamp"] = .string("later") }
        #expect(rig.pending(.approval).isEmpty)
    }

    /// Both are asked about at once, before either is answered.
    @Test func callsMadeTogetherWaitAndClearSeparately() throws {
        var rig = Rig()
        try rig.send("before-agent")
        for name in ["before-tool", "notification"] {
            for text in ["one", "two"] { try rig.send(name, edit: Self.command(text)) }
        }
        #expect(rig.pending(.approval).count == 2)
        try rig.send("after-tool", edit: Self.command("one"))
        #expect(rig.pending(.approval).map(\.action?.displayDetail) == ["two"])
    }

    @Test func askingAgainAboutOneCallKeepsOneRequest() throws {
        var rig = Rig()
        try rig.send("before-agent", "before-tool", "notification", "notification", "after-tool")
        #expect(rig.state.items.filter { $0.kind == .approval }.count == 1)
        #expect(rig.pending(.approval).isEmpty)
    }

    @Test func anEditIsShownByItsFile() throws {
        var rig = Rig()
        try rig.send("before-agent", "before-tool-edit", "notification-edit")
        #expect(rig.session?.currentActivity?.label == "Write new.txt")
        #expect(rig.pending(.approval).map(\.action?.displayDetail) == ["/Users/dev/project/new.txt"])
        #expect(rig.pending(.approval).map(\.action?.toolName) == ["Write"])
    }

    @Test func eachQuestionInATurnAsksForInput() throws {
        var rig = Rig()
        try rig.send("before-agent")
        for _ in 1...2 {
            try rig.send("before-tool-question", "notification-question")
            #expect(rig.pending(.input).count == 1)
            #expect(rig.pending(.approval).isEmpty)
            try rig.send("after-tool-question")
            #expect(rig.pending(.input).isEmpty)
        }
    }

    @Test func stoppingItAnnouncesNothing() throws {
        var rig = Rig()
        try rig.send("before-agent", "after-agent-stopped")
        #expect(rig.session?.phase == .idle)
        #expect(rig.state.items.isEmpty)
    }

    @Test func everyTurnIsAnnouncedOnce() throws {
        var rig = Rig()
        try rig.send("before-agent", "after-agent", "after-agent")
        try rig.send("before-agent", "after-agent") { $0["timestamp"] = .string("later") }
        #expect(rig.state.items.filter { $0.kind == .readyForReview }.count == 2)
    }

    /// It reports its end twice.
    @Test func endingTheSessionClearsIt() throws {
        var rig = Rig()
        try rig.send("before-agent", "before-tool", "notification", "session-end", "session-end")
        #expect(rig.session?.phase == .ended)
        #expect(PriorityResolver.buckets(items: rig.state.items, sessions: rig.state.sessions, now: rig.now).isEmpty)
    }

    @Test func otherMessagesAreIgnored() {
        var ingest = AgentIngest()
        for payload: JSONValue in [
            .object([:]),
            .object(["hook_event_name": .string("New"), "session_id": .string("a")]),
            .object(["hook_event_name": .string("Notification"), "session_id": .string("a")]),
        ] {
            #expect(ingest.events(from: ObservationEnvelope(provider: .gemini, payload: payload), receivedAt: .now).isEmpty)
        }
    }
}
