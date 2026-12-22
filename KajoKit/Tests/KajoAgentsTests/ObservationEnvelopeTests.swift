import Foundation
import KajoAgents
import Testing

@Suite("Observation envelope")
struct ObservationEnvelopeTests {
    @Test func roundTripPreservesProviderPayload() throws {
        let envelope = ObservationEnvelope(provider: .claudeCode, payload: .object([
            "hook_event_name": .string("SessionStart"),
            "unknown": .array([.bool(true), .number(42), .null]),
        ]))
        #expect(try ObservationEnvelope.decode(envelope.encoded()) == envelope)
    }

    @Test func ignoresNewEnvelopeFieldsAndAcceptsUnknownHookEvents() throws {
        let data = Data(#"{"protocolVersion":1,"provider":"codex","payload":{"hook_event_name":"FutureEvent"},"future":true}"#.utf8)
        #expect(try ObservationEnvelope.decode(data).payload["hook_event_name"] == .string("FutureEvent"))
    }

    @Test(arguments: [
        #"{"protocolVersion":2,"provider":"codex","payload":{}}"#,
        #"{"provider":"codex","payload":{}}"#,
        #"{"protocolVersion":1,"provider":"unknown","payload":{}}"#,
        #"{"protocolVersion":1,"provider":"codex","payload":[]}"#,
        #"{"protocolVersion":1,"provider":"codex","payload":null}"#,
        "not JSON", "",
    ])
    func rejectsInvalidEnvelopes(json: String) {
        #expect(throws: (any Error).self) { try ObservationEnvelope.decode(Data(json.utf8)) }
    }

    @Test func enforcesByteLimitIncludingMultibyteText() throws {
        let base = ObservationEnvelope(provider: .codex, payload: .object(["text": .string("")]))
        let padding = ObservationEnvelope.maximumMessageBytes - (try base.encoded().count)
        let boundary = ObservationEnvelope(provider: .codex, payload: .object(["text": .string(String(repeating: "a", count: padding))]))
        #expect(try boundary.encoded().count == ObservationEnvelope.maximumMessageBytes)
        #expect(try ObservationEnvelope.decode(boundary.encoded()) == boundary)
        let tooLarge = ObservationEnvelope(provider: .codex, payload: .object(["text": .string(String(repeating: "é", count: padding))]))
        #expect(throws: ObservationEnvelope.ValidationError.invalidSize) { try tooLarge.encoded() }
        #expect(throws: ObservationEnvelope.ValidationError.invalidSize) {
            try ObservationEnvelope.decode(Data(repeating: 32, count: ObservationEnvelope.maximumMessageBytes + 1))
        }
    }
}
