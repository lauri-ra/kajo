import Darwin
import Foundation
import KajoAgents

/// One frame per connection: a four-byte big-endian JSON byte count, then JSON.
/// No response is sent. All descriptors and buffers belong to a private serial
/// queue; handlers must return promptly and hand app work to the main actor.
public final class ObservationListener: @unchecked Sendable {
    private let path: String
    private let receive: @Sendable (ObservationEnvelope) -> Void
    private let queue = DispatchQueue(label: "com.lauri-ra.Kajo.observation")
    private let queueKey = DispatchSpecificKey<Void>()
    private var listener: (any DispatchSourceRead)?
    private var lease: EndpointLease?
    private var connections: [Int32: Connection] = [:]

    public init(socketPath: String = ObservationEndpoint.defaultSocketPath,
                receive: @escaping @Sendable (ObservationEnvelope) -> Void) {
        path = socketPath
        self.receive = receive
        queue.setSpecific(key: queueKey, value: ())
    }

    /// Idempotent. Startup errors affect observation only, never app launch.
    public func start() throws {
        try queue.sync {
            guard listener == nil else { return }
            // Validate the pathname before creating any files.
            try UnixSocket.address(path) { _, _ in }
            let lease = try EndpointLease(path: path)
            let fd = try UnixSocket.make()
            do {
                guard try UnixSocket.address(path, { Darwin.bind(fd, $0, $1) }) == 0 else {
                    throw UnixSocket.failure("bind")
                }
                lease.didBind()
                guard chmod(path, 0o600) == 0, Darwin.listen(fd, Int32(ObservationLimits.maximumConnections)) == 0 else {
                    throw UnixSocket.failure("listen")
                }
            } catch {
                close(fd)
                throw error
            }
            let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
            source.setEventHandler { [weak self] in self?.acceptConnections(fd) }
            source.setCancelHandler { close(fd) }
            self.lease = lease
            listener = source
            source.resume()
        }
    }

    public func stop() {
        if DispatchQueue.getSpecific(key: queueKey) != nil { stopOnQueue() }
        else { queue.sync { stopOnQueue() } }
    }

    deinit { stop() }

    private func stopOnQueue() {
        listener?.cancel()
        listener = nil
        for fd in Array(connections.keys) { finish(fd) }
        lease = nil
    }

    private func acceptConnections(_ fd: Int32) {
        // Limit work per dispatch as well as open connections, so a busy
        // accept queue cannot starve connection deadlines or stop().
        for _ in 0..<ObservationLimits.maximumConnections {
            let client = accept(fd, nil, nil)
            guard client >= 0 else { return }
            guard connections.count < ObservationLimits.maximumConnections,
                  UnixSocket.peerIsCurrentUser(client),
                  (try? UnixSocket.configure(client)) != nil else {
                close(client)
                continue
            }
            let source = DispatchSource.makeReadSource(fileDescriptor: client, queue: queue)
            let timer = DispatchSource.makeTimerSource(queue: queue)
            let connection = Connection(source: source, timer: timer)
            connections[client] = connection
            source.setEventHandler { [weak self] in self?.read(client) }
            source.setCancelHandler { close(client) }
            timer.setEventHandler { [weak self] in self?.finish(client) }
            timer.schedule(deadline: .now() + .seconds(ObservationLimits.connectionTimeoutSeconds))
            source.resume()
            timer.resume()
        }
    }

    private func read(_ fd: Int32) {
        guard let connection = connections[fd] else { return }
        var chunk = [UInt8](repeating: 0, count: 8192)
        while !connection.deadline.expired {
            let remaining = (connection.length ?? 4) - connection.bytes.count
            let count = Darwin.read(fd, &chunk, min(remaining, chunk.count))
            if count < 0 {
                if errno == EINTR { continue }
                if errno == EAGAIN || errno == EWOULDBLOCK { return }
                break
            }
            if count == 0 { break }
            connection.bytes.append(contentsOf: chunk.prefix(count))
            guard connection.bytes.count == (connection.length ?? 4) else { continue }

            if connection.length == nil {
                let length = connection.bytes.reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
                guard length > 0, length <= ObservationEnvelope.maximumMessageBytes else { break }
                connection.length = Int(length)
                connection.bytes.removeAll(keepingCapacity: true)
            } else {
                let envelope = try? ObservationEnvelope.decode(connection.bytes)
                finish(fd)
                if let envelope { receive(envelope) }
                return
            }
        }
        finish(fd)
    }

    private func finish(_ fd: Int32) {
        guard let connection = connections.removeValue(forKey: fd) else { return }
        connection.timer.cancel()
        connection.source.cancel()
    }

    private final class Connection {
        let source: any DispatchSourceRead
        let timer: any DispatchSourceTimer
        let deadline = IODeadline(timeout: ObservationLimits.connectionTimeout)
        var bytes = Data()
        var length: Int?

        init(source: any DispatchSourceRead, timer: any DispatchSourceTimer) {
            self.source = source
            self.timer = timer
        }
    }
}

/// A stable lock file prevents a second app from unlinking a live listener.
/// Only the lock holder removes a stale socket. Never unlink the lock file:
/// replacing its inode would let two processes hold different locks.
private final class EndpointLease {
    private let path: String
    private let lock: Int32
    private var boundFile: stat?

    init(path: String) throws {
        self.path = path
        let directory = URL(filePath: path).deletingLastPathComponent().path
        try FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        guard let info = UnixSocket.fileInfo(directory), UnixSocket.isPrivate(info, type: S_IFDIR) else {
            throw ObservationTransportError.unsafeEndpoint
        }
        let lock = open(path + ".lock", O_CREAT | O_RDWR | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard lock >= 0 else { throw UnixSocket.failure("open listener lock") }
        do {
            var info = stat()
            guard fstat(lock, &info) == 0, UnixSocket.isPrivate(info, type: S_IFREG), info.st_nlink == 1 else {
                throw ObservationTransportError.unsafeEndpoint
            }
            guard flock(lock, LOCK_EX | LOCK_NB) == 0 else { throw ObservationTransportError.alreadyRunning }
            if let existing = UnixSocket.fileInfo(path) {
                guard UnixSocket.isPrivate(existing, type: S_IFSOCK) else {
                    throw ObservationTransportError.unsafeEndpoint
                }
                guard unlink(path) == 0 else { throw UnixSocket.failure("remove stale socket") }
            }
        } catch {
            flock(lock, LOCK_UN)
            close(lock)
            throw error
        }
        self.lock = lock
    }

    func didBind() { boundFile = UnixSocket.fileInfo(path) }

    deinit {
        if let boundFile, let current = UnixSocket.fileInfo(path),
           current.st_dev == boundFile.st_dev, current.st_ino == boundFile.st_ino {
            unlink(path)
        }
        // Explicit unlock also releases the lease if a concurrently launching
        // child briefly inherited this descriptor before its close-on-exec.
        flock(lock, LOCK_UN)
        close(lock)
    }
}
