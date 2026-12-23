import Foundation
import KajoAgents
import Testing

@Suite("Session locator")
struct SessionLocatorTests {
    private let claude = SessionLocator.claudeAppBundleID

    @Test func aClaudeAppChatGetsALink() throws {
        let locator = try #require(SessionLocator(environment: [
            "__CFBundleIdentifier": claude, "CLAUDE_CODE_HOST_SESSION_ID": "local_0a1b-2c3d", "PATH": "/bin",
        ]))
        #expect(locator.claudeChatURL?.absoluteString == "claude://code/continue?session=local_0a1b-2c3d")
    }

    @Test func aTerminalIsKnownOnlyByItsApp() throws {
        let locator = try #require(SessionLocator(environment: ["__CFBundleIdentifier": "com.mitchellh.ghostty"]))
        #expect(locator.applicationBundleID == "com.mitchellh.ghostty")
        #expect(locator.claudeChatURL == nil)
        #expect(SessionLocator(environment: ["PATH": "/bin"]) == nil)
    }

    @Test(arguments: ["", "local_", "new", "local_a/../new", "local_a?prompt=x", "local_a\n", "session_a"])
    func anUnexpectedChatNameNeverReachesALink(id: String) {
        #expect(SessionLocator(applicationBundleID: claude, hostSessionID: id).claudeChatURL == nil)
    }

    @Test func theLocatorReachesTheSessionAndOutlivesEventsWithoutOne() throws {
        let locator = SessionLocator(applicationBundleID: claude, hostSessionID: "local_a")
        let payload = try JSONDecoder().decode(JSONValue.self, from: Fixture.data("user-prompt-submit.json"))
        let sent = ObservationEnvelope(provider: .claudeCode, payload: payload, locator: locator)
        var ingest = ClaudeCodeIngest()
        var state = AgentState()
        for envelope in [try ObservationEnvelope.decode(sent.encoded()),
                         ObservationEnvelope(provider: .claudeCode, payload: payload)] {
            state = EventReducer.reduce(ingest.events(from: envelope, receivedAt: .now), into: state, now: .now)
        }
        #expect(state.sessions.map(\.locator) == [locator])
    }

    @Test func aMalformedLocatorDoesNotLoseTheObservation() throws {
        let data = Data(#"{"protocolVersion":1,"provider":"codex","payload":{},"locator":"nonsense"}"#.utf8)
        #expect(try ObservationEnvelope.decode(data).locator == nil)
    }
}
