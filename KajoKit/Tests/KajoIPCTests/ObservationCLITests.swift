import Darwin
import Foundation
import KajoKit
import Testing
@testable import KajoIPC

@Suite("Local observation CLI")
struct ObservationCLITests {
    private var executable: URL {
        URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appending(path: ".build/debug/kajo-observe")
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
        process.arguments = ["--socket", endpoint.path]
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

    private func run(_ data: Data, endpoint: TestEndpoint) async throws {
        let inputURL = URL(filePath: endpoint.directory).appending(path: "input.json")
        try data.write(to: inputURL)
        let input = try FileHandle(forReadingFrom: inputURL)
        defer { try? input.close() }
        let output = Pipe()
        let errors = Pipe()
        let process = Process()
        process.executableURL = executable
        process.arguments = ["--socket", endpoint.path]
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
