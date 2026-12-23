import Darwin
import Foundation
import KajoAgents

public enum ObservationClient {
    /// `true` means the frame was written, not that the app processed it. Every
    /// failure is a dropped observation, never an approval or a provider error.
    @discardableResult
    public static func send(_ envelope: ObservationEnvelope,
                            socketPath: String = ObservationEndpoint.defaultSocketPath) -> Bool {
        let deadline = IODeadline(timeout: ObservationLimits.clientTimeout)
        guard let data = try? envelope.encoded() else { return false }
        return send(data, socketPath: socketPath, deadline: deadline)
    }

    /// Used by the local CLI. Its deadline includes reading stdin, so a pipe
    /// whose writer stays open cannot hold the invoking process indefinitely.
    /// When `provider` is supplied, stdin is wrapped as that provider's raw hook
    /// payload; otherwise stdin must already be a complete `ObservationEnvelope`.
    @discardableResult
    public static func forwardStandardInput(provider: AgentProvider? = nil,
                                            socketPath: String = ObservationEndpoint.defaultSocketPath) -> Bool {
        let deadline = IODeadline(timeout: ObservationLimits.clientTimeout)
        var data = Data()
        var chunk = [UInt8](repeating: 0, count: 8192)
        while deadline.wait(for: STDIN_FILENO, events: Int16(POLLIN)) {
            let count = Darwin.read(STDIN_FILENO, &chunk, chunk.count)
            if count < 0 {
                if errno == EINTR || errno == EAGAIN { continue }
                return false
            }
            if count == 0 {
                guard let message = prepareMessage(data, provider: provider) else { return false }
                return send(message, socketPath: socketPath, deadline: deadline)
            }
            guard data.count + count <= ObservationEnvelope.maximumMessageBytes else { return false }
            data.append(contentsOf: chunk.prefix(count))
        }
        return false
    }

    private static func prepareMessage(_ data: Data, provider: AgentProvider?) -> Data? {
        if let provider {
            guard !data.isEmpty,
                  let payload = try? JSONDecoder().decode(JSONValue.self, from: data)
            else { return nil }
            let locator = SessionLocator(environment: ProcessInfo.processInfo.environment,
                                         processID: AgentProcess.current())
            // A payload close to the size limit matters more than where it came from.
            return (try? ObservationEnvelope(provider: provider, payload: payload, locator: locator).encoded())
                ?? (try? ObservationEnvelope(provider: provider, payload: payload).encoded())
        }
        guard (try? ObservationEnvelope.decode(data)) != nil else { return nil }
        return data
    }

    private static func send(_ data: Data, socketPath: String, deadline: IODeadline) -> Bool {
        guard !deadline.expired else { return false }
        let directory = URL(filePath: socketPath).deletingLastPathComponent().path
        guard let parent = UnixSocket.fileInfo(directory), UnixSocket.isPrivate(parent, type: S_IFDIR),
              let socket = UnixSocket.fileInfo(socketPath), UnixSocket.isPrivate(socket, type: S_IFSOCK),
              let fd = try? UnixSocket.make() else { return false }
        defer { close(fd) }

        guard let result = try? UnixSocket.address(socketPath, { connect(fd, $0, $1) }) else { return false }
        if result != 0 {
            guard errno == EINPROGRESS || errno == EAGAIN || errno == EINTR,
                  deadline.wait(for: fd, events: Int16(POLLOUT)) else { return false }
            var error: Int32 = 0
            var size = socklen_t(MemoryLayout.size(ofValue: error))
            guard getsockopt(fd, SOL_SOCKET, SO_ERROR, &error, &size) == 0, error == 0 else { return false }
        }
        guard UnixSocket.peerIsCurrentUser(fd) else { return false }

        var length = UInt32(data.count).bigEndian
        var frame = withUnsafeBytes(of: &length) { Data($0) }
        frame.append(data)
        return frame.withUnsafeBytes { bytes in
            var offset = 0
            while offset < bytes.count && !deadline.expired {
                let count = Darwin.write(fd, bytes.baseAddress!.advanced(by: offset), bytes.count - offset)
                if count > 0 { offset += count; continue }
                if count < 0 && errno == EINTR { continue }
                guard count < 0, errno == EAGAIN || errno == EWOULDBLOCK,
                      deadline.wait(for: fd, events: Int16(POLLOUT)) else { return false }
            }
            return offset == bytes.count
        }
    }
}
