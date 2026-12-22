import Darwin
import Foundation
import KajoAgents
import Synchronization
import Testing
@testable import KajoIPC

@Suite("Local observation transport")
struct ObservationTransportTests {
    private let envelope = ObservationEnvelope(provider: .claudeCode, payload: .object([
        "hook_event_name": .string("SessionStart"), "session_id": .string("test-session"),
    ]))

    @Test func clientDeliversAnEnvelopeAndSocketIsPrivate() async throws {
        let endpoint = try TestEndpoint()
        let inbox = Inbox()
        let listener = ObservationListener(socketPath: endpoint.path) { inbox.append($0) }
        try listener.start()
        defer { listener.stop() }
        try listener.start()
        #expect(try #require(UnixSocket.fileInfo(endpoint.directory)).st_mode & 0o777 == 0o700)
        #expect(try #require(UnixSocket.fileInfo(endpoint.path)).st_mode & 0o777 == 0o600)
        #expect(ObservationClient.send(envelope, socketPath: endpoint.path))
        try await eventually { inbox.values == [envelope] }
        listener.stop()
        #expect(UnixSocket.fileInfo(endpoint.path) == nil)
        try listener.start()
        #expect(ObservationClient.send(envelope, socketPath: endpoint.path))
        try await eventually { inbox.values.count == 2 }
    }

    @Test func receivesFragmentedHeaderAndBody() async throws {
        let endpoint = try TestEndpoint()
        let inbox = Inbox()
        let listener = ObservationListener(socketPath: endpoint.path) { inbox.append($0) }
        try listener.start()
        defer { listener.stop() }
        let fd = try connectTo(endpoint.path)
        defer { close(fd) }
        let frame = try framed(envelope.encoded())
        for part in [frame.prefix(2), frame.dropFirst(2).prefix(7), frame.dropFirst(9)] {
            try writeAll(Data(part), to: fd)
            try await Task.sleep(for: .milliseconds(10))
        }
        try await eventually { inbox.values == [envelope] }
    }

    @Test func deliversMaximumSizeFrameAcrossMultipleReads() async throws {
        let endpoint = try TestEndpoint()
        let inbox = Inbox()
        let listener = ObservationListener(socketPath: endpoint.path) { inbox.append($0) }
        try listener.start()
        defer { listener.stop() }
        let overhead = try ObservationEnvelope(provider: .codex, payload: .object(["text": .string("")])).encoded().count
        let large = ObservationEnvelope(provider: .codex, payload: .object([
            "text": .string(String(repeating: "x", count: ObservationEnvelope.maximumMessageBytes - overhead)),
        ]))
        #expect(ObservationClient.send(large, socketPath: endpoint.path))
        try await eventually { inbox.values == [large] }
    }

    @Test func rejectsBadConnectionsAndKeepsListening() async throws {
        let endpoint = try TestEndpoint()
        let inbox = Inbox()
        let listener = ObservationListener(socketPath: endpoint.path) { inbox.append($0) }
        try listener.start()
        defer { listener.stop() }
        let invalidFrames = [
            framed(Data("not JSON".utf8)),
            framed(Data(#"{"protocolVersion":99,"provider":"codex","payload":{}}"#.utf8)),
            framed(Data(#"{"protocolVersion":1,"provider":"codex","payload":[]}"#.utf8)),
            Data([0, 1, 0, 1]), // Declares 64 KiB + 1, without sending a body.
            Data([255, 255, 255, 255]),
            Data([0, 0, 0, 0]),
            Data([0, 0]), // Incomplete header.
            Data([0, 0, 0, 10, 123]), // Incomplete body.
        ]
        for frame in invalidFrames {
            let fd = try connectTo(endpoint.path)
            try writeAll(frame, to: fd)
            shutdown(fd, SHUT_WR)
            #expect(await disconnected(fd))
            close(fd)
        }
        #expect(ObservationClient.send(envelope, socketPath: endpoint.path))
        try await eventually { inbox.values.count == 1 }
        #expect(inbox.values == [envelope])
    }

    @Test func slowConnectionExpiresWithoutBlockingOtherClients() async throws {
        let endpoint = try TestEndpoint()
        let inbox = Inbox()
        let listener = ObservationListener(socketPath: endpoint.path) { inbox.append($0) }
        try listener.start()
        defer { listener.stop() }
        let slow = try connectTo(endpoint.path)
        defer { close(slow) }
        try writeAll(Data([0]), to: slow)
        #expect(ObservationClient.send(envelope, socketPath: endpoint.path))
        try await eventually { inbox.values == [envelope] }
        #expect(await disconnected(slow))
    }

    @Test func connectionLimitRecoversAfterIdleClientsExpire() async throws {
        let endpoint = try TestEndpoint()
        let inbox = Inbox()
        let listener = ObservationListener(socketPath: endpoint.path) { inbox.append($0) }
        try listener.start()
        defer { listener.stop() }
        var clients: [Int32] = []
        defer { clients.forEach { close($0) } }
        for _ in 0..<ObservationLimits.maximumConnections {
            clients.append(try await connectWhenAccepting(endpoint.path))
        }
        let excess = try await connectWhenAccepting(endpoint.path)
        defer { close(excess) }
        #expect(await disconnected(excess))
        for fd in clients { #expect(await disconnected(fd)) }
        #expect(ObservationClient.send(envelope, socketPath: endpoint.path))
        try await eventually { inbox.values == [envelope] }
    }

    @Test func secondListenerCannotReplaceFirst() async throws {
        let endpoint = try TestEndpoint()
        let inbox = Inbox()
        let first = ObservationListener(socketPath: endpoint.path) { inbox.append($0) }
        let second = ObservationListener(socketPath: endpoint.path) { _ in }
        try first.start()
        defer { first.stop(); second.stop() }
        #expect(throws: ObservationTransportError.alreadyRunning) { try second.start() }
        #expect(ObservationClient.send(envelope, socketPath: endpoint.path))
        try await eventually { inbox.values == [envelope] }
    }

    @Test func replacesStaleSocketButPreservesUnexpectedFiles() throws {
        let endpoint = try TestEndpoint()
        let stale = try bindSocket(endpoint.path)
        close(stale)
        let listener = ObservationListener(socketPath: endpoint.path) { _ in }
        try listener.start()
        listener.stop()
        let sentinel = Data("do not remove".utf8)
        try sentinel.write(to: URL(filePath: endpoint.path))
        #expect(throws: ObservationTransportError.unsafeEndpoint) { try listener.start() }
        #expect(try Data(contentsOf: URL(filePath: endpoint.path)) == sentinel)
    }

    @Test func refusesPublicDirectoryAndSymlink() throws {
        let endpoint = try TestEndpoint()
        #expect(chmod(endpoint.directory, 0o755) == 0)
        let listener = ObservationListener(socketPath: endpoint.path) { _ in }
        #expect(throws: ObservationTransportError.unsafeEndpoint) { try listener.start() }
        #expect(chmod(endpoint.directory, 0o700) == 0)
        #expect(symlink("/tmp", endpoint.path) == 0)
        #expect(throws: ObservationTransportError.unsafeEndpoint) { try listener.start() }
        #expect((UnixSocket.fileInfo(endpoint.path)?.st_mode ?? 0) & S_IFMT == S_IFLNK)
    }

    @Test func unavailableListenerDropsImmediately() throws {
        let endpoint = try TestEndpoint()
        let start = ContinuousClock.now
        #expect(!ObservationClient.send(envelope, socketPath: endpoint.path))
        #expect(start.duration(to: .now) < .milliseconds(500))
    }

    @Test func unresponsiveListenerCannotHoldClient() throws {
        let endpoint = try TestEndpoint()
        let stalled = try bindSocket(endpoint.path)
        defer { close(stalled) }
        var small: Int32 = 1024
        #expect(setsockopt(stalled, SOL_SOCKET, SO_RCVBUF, &small, socklen_t(MemoryLayout.size(ofValue: small))) == 0)
        #expect(listen(stalled, 1) == 0)
        let large = ObservationEnvelope(provider: .codex, payload: .object(["text": .string(String(repeating: "x", count: 60_000))]))
        let start = ContinuousClock.now
        #expect(!ObservationClient.send(large, socketPath: endpoint.path))
        #expect(start.duration(to: .now) >= .milliseconds(200))
        #expect(start.duration(to: .now) < .milliseconds(750))
    }

    @Test func rejectsLongAndNulPaths() {
        for path in [String(repeating: "x", count: 104), "/tmp/a\0b"] {
            let listener = ObservationListener(socketPath: path) { _ in }
            #expect(throws: ObservationTransportError.invalidPath) { try listener.start() }
        }
    }
}

final class TestEndpoint {
    let directory: String
    var path: String { directory + "/kajo.sock" }

    init() throws {
        directory = "/tmp/kajo-" + UUID().uuidString
        try FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: false,
                                                attributes: [.posixPermissions: 0o700])
    }

    deinit { try? FileManager.default.removeItem(atPath: directory) }
}

final class Inbox: Sendable {
    private let storage = Mutex<[ObservationEnvelope]>([])
    var values: [ObservationEnvelope] { storage.withLock { $0 } }
    func append(_ envelope: ObservationEnvelope) { storage.withLock { $0.append(envelope) } }
}

enum TestFailure: Error { case timeout }

func eventually(_ predicate: @Sendable () -> Bool) async throws {
    let end = ContinuousClock.now.advanced(by: .seconds(3))
    while !predicate() {
        guard ContinuousClock.now < end else { throw TestFailure.timeout }
        try await Task.sleep(for: .milliseconds(10))
    }
}

func connectTo(_ path: String) throws -> Int32 {
    let fd = try UnixSocket.make()
    do {
        try #require(UnixSocket.address(path, { connect(fd, $0, $1) }) == 0)
        return fd
    } catch { close(fd); throw error }
}

/// The system refuses connections made faster than the listener accepts them,
/// which a tight loop can manage.
func connectWhenAccepting(_ path: String) async throws -> Int32 {
    let end = ContinuousClock.now.advanced(by: .seconds(1))
    while true {
        let fd = try UnixSocket.make()
        if try UnixSocket.address(path, { connect(fd, $0, $1) }) == 0 { return fd }
        let reason = errno
        close(fd)
        guard reason == ECONNREFUSED, ContinuousClock.now < end else { throw TestFailure.timeout }
        try await Task.sleep(for: .milliseconds(1))
    }
}

func bindSocket(_ path: String) throws -> Int32 {
    let fd = try UnixSocket.make()
    do {
        try #require(UnixSocket.address(path, { bind(fd, $0, $1) }) == 0)
        try #require(chmod(path, 0o600) == 0)
        return fd
    } catch { close(fd); throw error }
}

func framed(_ data: Data) -> Data {
    var count = UInt32(data.count).bigEndian
    var frame = withUnsafeBytes(of: &count) { Data($0) }
    frame.append(data)
    return frame
}

func writeAll(_ data: Data, to fd: Int32) throws {
    let deadline = IODeadline(timeout: .seconds(2))
    try data.withUnsafeBytes { bytes in
        var offset = 0
        while offset < bytes.count {
            guard deadline.wait(for: fd, events: Int16(POLLOUT)) else { throw TestFailure.timeout }
            let count = Darwin.write(fd, bytes.baseAddress!.advanced(by: offset), bytes.count - offset)
            try #require(count > 0)
            offset += count
        }
    }
}

func disconnected(_ fd: Int32) async -> Bool {
    let end = ContinuousClock.now.advanced(by: .seconds(2))
    var byte: UInt8 = 0
    while ContinuousClock.now < end {
        let result = Darwin.read(fd, &byte, 1)
        if result == 0 || (result < 0 && errno == ECONNRESET) { return true }
        try? await Task.sleep(for: .milliseconds(10))
    }
    return false
}
