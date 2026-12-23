import Darwin
import Foundation
import KajoAgents
import Testing
@testable import KajoIPC

@Suite("Local observation CLI")
struct ObservationCLITests {
    private var executable: URL {
        URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appending(path: ".build/debug/kajo-observe")
    }

    private var claudeCodeFixtures: URL {
        URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "Fixtures/ClaudeCode")
    }

    @Test func executableDeliversWithoutWritingAResponse() async throws {
        let endpoint = try TestEndpoint()
        let inbox = Inbox()
        let listener = ObservationListener(socketPath: endpoint.path) { inbox.append($0) }
        try listener.start()
        defer { listener.stop() }
        let envelope = ObservationEnvelope(provider: .codex, payload: .object(["hook_event_name": .string("Stop")]))
        try await run(Data(try envelope.encoded()), endpoint: endpoint)
        try await eventually { inbox.values == [envelope] }
    }

    @Test func wrapsRawClaudeCodeFixturesAndReachesAttentionQueue() async throws {
        let endpoint = try TestEndpoint()
        let inbox = Inbox()
        let listener = ObservationListener(socketPath: endpoint.path) { inbox.append($0) }
        try listener.start()
        defer { listener.stop() }

        let fixtures = [
            ("session-start-interactive.json", ["--provider", "claudeCode", "--socket", endpoint.path]),
            ("pre-tool-use-before-permission-request.json", ["--socket", endpoint.path, "--provider", "claudeCode"]),
            ("permission-request.json", ["--provider", "claudeCode", "--socket", endpoint.path]),
        ]
        for (name, arguments) in fixtures {
            let raw = try Data(contentsOf: claudeCodeFixtures.appending(path: name))
            try await run(raw, endpoint: endpoint, arguments: arguments)
        }
        try await eventually { inbox.values.count == fixtures.count }
        #expect(inbox.values.allSatisfy {
            $0.protocolVersion == ObservationEnvelope.currentVersion && $0.provider == .claudeCode
        })

        let now = Date(timeIntervalSince1970: 1_700_000_000)
        var ingest = ClaudeCodeIngest()
        var state = AgentState()
        for envelope in inbox.values {
            state = EventReducer.reduce(ingest.events(from: envelope, receivedAt: now), into: state, now: now)
        }
        let buckets = PriorityResolver.buckets(items: state.items, sessions: state.sessions, now: now)
        #expect(buckets.count == 2)
        guard case .needsYou(let rows) = try #require(buckets.first),
              case .background(let sessions) = buckets.last else {
            Issue.record("Expected wrapped approval fixture in needsYou and live session in background")
            return
        }
        #expect(rows.count == 1)
        #expect(rows.first?.item.kind == .approval)
        #expect(rows.first?.item.action?.toolName == "Write")
        #expect(sessions.count == 1)
        #expect(PriorityResolver.collapsed(items: state.items, sessions: state.sessions, now: now) == .attention(
            headline: "kajo needs approval",
            overflow: 0,
            confidence: .providerConfirmed
        ))
    }

    @Test func dropsInvalidWrappedInputAndArgumentsSilently() async throws {
        let endpoint = try TestEndpoint()
        let inbox = Inbox()
        let listener = ObservationListener(socketPath: endpoint.path) { inbox.append($0) }
        try listener.start()
        defer { listener.stop() }

        let invalidPayloads: [Data] = [
            Data(),
            Data("invalid JSON".utf8),
            Data(#"{"hook_event_name":"Stop"} trailing"#.utf8),
            Data("[]".utf8),
            Data(#""string""#.utf8),
            Data("42".utf8),
            Data("true".utf8),
            Data("null".utf8),
            Data(repeating: 32, count: ObservationEnvelope.maximumMessageBytes + 1),
        ]
        for payload in invalidPayloads {
            try await run(payload, endpoint: endpoint, arguments: ["--provider", "claudeCode", "--socket", endpoint.path])
        }

        let validObject = Data(#"{"hook_event_name":"Stop"}"#.utf8)
        let invalidArguments: [[String]] = [
            ["--provider"],
            ["--socket"],
            ["--provider", "unknown", "--socket", endpoint.path],
            ["--provider", "claudeCode", "--provider", "codex", "--socket", endpoint.path],
            ["--socket", endpoint.path, "--socket", endpoint.path],
            ["--unknown", "value", "--socket", endpoint.path],
            ["unexpected"],
        ]
        for arguments in invalidArguments {
            try await run(validObject, endpoint: endpoint, arguments: arguments)
        }

        try await run(validObject, endpoint: endpoint, arguments: ["--provider", "codex", "--socket", endpoint.path])
        let expected = ObservationEnvelope(provider: .codex, payload: .object(["hook_event_name": .string("Stop")]),
                                           locator: SessionLocator(processID: ProcessInfo.processInfo.processIdentifier,
                                                                   applicationBundleID: "com.example.terminal"))
        try await eventually { inbox.values == [expected] }
    }

    /// An edit's request holds the whole file, and losing it would hide a waiting agent.
    @Test func cutsLongTextsInsteadOfDroppingTheMessage() async throws {
        let endpoint = try TestEndpoint()
        let inbox = Inbox()
        let listener = ObservationListener(socketPath: endpoint.path) { inbox.append($0) }
        try listener.start()
        defer { listener.stop() }

        let file = String(repeating: "x", count: 1_000_000)
        let payload = JSONValue.object([
            "hook_event_name": .string("Notification"), "tool_response": .string(file),
            "details": .object(["filePath": .string("/project/big.txt"), "newContent": .string(file)]),
        ])
        try await run(JSONEncoder().encode(payload), endpoint: endpoint,
                      arguments: ["--provider", "gemini", "--socket", endpoint.path])
        try await eventually { inbox.values.count == 1 }
        let received = try #require(inbox.values.first)
        #expect(received.payload["details"]?["filePath"] == .string("/project/big.txt"))
        #expect(received.payload["details"]?["newContent"]?.stringValue?.count == 1_000)
        #expect(received.payload["tool_response"] == nil)
        #expect(received.locator != nil)
    }

    @Test(arguments: [false, true])
    func unavailableOrUnresponsiveListenerStillExitsSuccessfully(stalled: Bool) async throws {
        let endpoint = try TestEndpoint()
        let fd: Int32 = stalled ? try bindSocket(endpoint.path) : -1
        defer { if fd >= 0 { close(fd) } }
        if stalled {
            var small: Int32 = 1024
            try #require(setsockopt(fd, SOL_SOCKET, SO_RCVBUF, &small, socklen_t(MemoryLayout.size(ofValue: small))) == 0)
            try #require(listen(fd, 1) == 0)
        }
        let envelope = ObservationEnvelope(provider: .codex, payload: .object(["text": .string(String(repeating: "x", count: 60_000))]))
        try await run(envelope.encoded(), endpoint: endpoint)
    }

    @Test(arguments: [Data("invalid JSON".utf8), Data(repeating: 32, count: 65_537)])
    func invalidInputStillExitsSuccessfully(data: Data) async throws {
        try await run(data, endpoint: TestEndpoint())
    }

    @Test func openInputPipeCannotHoldClient() async throws {
        let endpoint = try TestEndpoint()
        let input = Pipe()
        // Intentionally keep the writer open and silent through process exit.
        defer { try? input.fileHandleForWriting.close() }
        let process = Process()
        process.executableURL = executable
        process.arguments = ["--provider", "claudeCode", "--socket", endpoint.path]
        process.standardInput = input
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        let start = ContinuousClock.now
        try process.run()
        defer { if process.isRunning { process.terminate() } }
        try await eventually { !process.isRunning }
        #expect(process.terminationStatus == 0)
        // The allowance includes executable startup and scheduling on a busy
        // test host; the client's own I/O budget is 250 ms.
        #expect(start.duration(to: .now) < .seconds(2))
    }

    private func run(_ data: Data, endpoint: TestEndpoint, arguments: [String]? = nil) async throws {
        let inputURL = URL(filePath: endpoint.directory).appending(path: "input.json")
        try data.write(to: inputURL)
        let input = try FileHandle(forReadingFrom: inputURL)
        defer { try? input.close() }
        let output = Pipe()
        let errors = Pipe()
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments ?? ["--socket", endpoint.path]
        // Fixed, since the client reports which app it was started from.
        process.environment = ["__CFBundleIdentifier": "com.example.terminal"]
        process.standardInput = input
        process.standardOutput = output
        process.standardError = errors
        let start = ContinuousClock.now
        try process.run()
        defer { if process.isRunning { process.terminate() } }
        try await eventually { !process.isRunning }
        #expect(process.terminationStatus == 0)
        #expect(start.duration(to: .now) < .seconds(2))
        #expect(output.fileHandleForReading.readDataToEndOfFile().isEmpty)
        #expect(errors.fileHandleForReading.readDataToEndOfFile().isEmpty)
    }
}
