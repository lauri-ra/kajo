import Foundation
import KajoAgents
import Testing

/// Replays what a real Codex sent, in the order it sent it.
@Suite struct CodexIngestTests {
    private struct Rig {
        var ingest = AgentIngest()
        var state = AgentState()
        var seconds: TimeInterval = 0

        var now: Date { Date(timeIntervalSinceReferenceDate: seconds) }
        var session: AgentSession? { state.sessions.first }
        var waiting: [AttentionItem] { state.items.filter { $0.kind == .approval && $0.status == .pending } }

        mutating func send(_ names: String..., edit: (inout [String: JSONValue]) -> Void = { _ in }) throws {
            for name in names {
                seconds += 1
                let url = Fixture.claudeCodeDirectory.deletingLastPathComponent().appending(path: "Codex/\(name).json")
                var fields = try JSONDecoder().decode([String: JSONValue].self, from: Data(contentsOf: url))
                edit(&fields)
                let envelope = ObservationEnvelope(provider: .codex, payload: .object(fields))
                state = EventReducer.reduce(ingest.events(from: envelope, receivedAt: now), into: state, now: now)
            }
        }
    }

    @Test func anApprovedCallIsShownWhileItWaitsAndThenCleared() throws {
        var rig = Rig()
        try rig.send("session-start", "user-prompt-submit", "pre-tool-use")
        #expect(rig.session?.phase == .running)
        #expect(rig.session?.currentActivity?.label == "Bash touch /Users/dev/project/outside.txt")
        try rig.send("permission-request")
        #expect(rig.waiting.map(\.action?.displayDetail) == ["touch /Users/dev/project/outside.txt"])
        try rig.send("post-tool-use")
        #expect(rig.waiting.isEmpty)
        try rig.send("stop")
        #expect(rig.session?.phase == .idle)
        #expect(rig.state.items.filter { $0.kind == .readyForReview }.count == 1)
    }

    /// Codex goes on after a refusal without reporting it.
    @Test func aRefusedCallIsClearedWhenTheTurnEnds() throws {
        var rig = Rig()
        try rig.send("user-prompt-submit", "pre-tool-use", "permission-request", "stop")
        #expect(rig.waiting.isEmpty)
    }

    @Test func interruptingStopsWithoutAnnouncingAnything() throws {
        var rig = Rig()
        try rig.send("user-prompt-submit", "pre-tool-use", "permission-request", "interrupt")
        #expect(rig.session?.phase == .idle)
        #expect(rig.session?.currentActivity == nil)
        #expect(rig.waiting.isEmpty)
        #expect(!rig.state.items.contains { $0.kind == .readyForReview })
    }

    @Test func aRequestWaitsOnWhileAnotherCallFinishes() throws {
        var rig = Rig()
        try rig.send("user-prompt-submit", "pre-tool-use", "permission-request")
        try rig.send("pre-tool-use", "post-tool-use") {
            $0["tool_use_id"] = .string("other")
            $0["tool_input"] = .object(["command": .string("ls")])
        }
        #expect(rig.waiting.count == 1)
    }

    @Test func endingTheSessionClearsIt() throws {
        var rig = Rig()
        try rig.send("user-prompt-submit", "pre-tool-use", "session-end")
        #expect(rig.session?.phase == .ended)
        #expect(PriorityResolver.buckets(items: rig.state.items, sessions: rig.state.sessions, now: rig.now).isEmpty)
    }

    @Test func anEditIsShownByItsFile() throws {
        var rig = Rig()
        try rig.send("user-prompt-submit")
        try rig.send("pre-tool-use") {
            $0["tool_name"] = .string("apply_patch")
            $0["tool_input"] = .object(["command": .string("*** Begin Patch\n*** Update File: src/main.swift\n@@\n*** End Patch")])
        }
        #expect(rig.session?.currentActivity?.label == "apply_patch main.swift")
    }

    @Test func subagentsAndCompactingDoNotDisturbTheMainSession() throws {
        var rig = Rig()
        try rig.send("user-prompt-submit", "pre-tool-use")
        let before = rig.session?.currentActivity
        try rig.send("pre-tool-use", "stop") { $0["agent_id"] = .string("sub") }
        try rig.send("session-start") { $0["source"] = .string("compact") }
        #expect(rig.session?.phase == .running)
        #expect(rig.session?.currentActivity == before)
    }

    @Test func anythingElseIsIgnored() {
        var ingest = AgentIngest()
        for payload: JSONValue in [.object([:]), .object(["hook_event_name": .string("New"), "session_id": .string("a")])] {
            #expect(ingest.events(from: ObservationEnvelope(provider: .codex, payload: payload), receivedAt: .now).isEmpty)
        }
    }
}
