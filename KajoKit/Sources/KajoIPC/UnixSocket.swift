import Darwin
import Foundation

public enum ObservationTransportError: Error, Equatable {
    case invalidPath
    case unsafeEndpoint
    case alreadyRunning
    case systemCall(String, Int32)
}

/// Shared limits apply to the entire operation, not separately to each read.
public enum ObservationLimits {
    public static let clientTimeout: Duration = .milliseconds(250)
    public static let connectionTimeout: Duration = .seconds(connectionTimeoutSeconds)
    public static let maximumConnections = 16

    /// What the helper reads from an agent, before cutting it to the message size.
    public static let maximumInputBytes = 4 * 1024 * 1024
    static let connectionTimeoutSeconds = 1
}

public enum ObservationEndpoint {
    public static var defaultSocketPath: String {
        FileManager.default.homeDirectoryForCurrentUser
            .appending(path: "Library/Application Support/com.lauri-ra.Kajo/kajo.sock").path
    }
}

struct IODeadline {
    private let end: ContinuousClock.Instant

    init(timeout: Duration) { end = ContinuousClock.now.advanced(by: timeout) }

    var expired: Bool { ContinuousClock.now >= end }

    func wait(for fd: Int32, events: Int16) -> Bool {
        while !expired {
            let left = ContinuousClock.now.duration(to: end).components
            let milliseconds = left.seconds * 1_000 + left.attoseconds / 1_000_000_000_000_000 + 1
            var descriptor = pollfd(fd: fd, events: events, revents: 0)
            let result = poll(&descriptor, 1, Int32(clamping: milliseconds))
            if result > 0 {
                // HUP may coexist with unread data or EOF on a pipe/socket.
                return descriptor.revents & (events | Int16(POLLHUP)) != 0
            }
            if result < 0 && errno != EINTR { return false }
        }
        return false
    }
}

enum UnixSocket {
    static func address<T>(_ path: String, _ body: (UnsafePointer<sockaddr>, socklen_t) throws -> T) throws -> T {
        var address = sockaddr_un()
        let bytes = Array(path.utf8)
        guard !bytes.isEmpty, !bytes.contains(0), bytes.count < MemoryLayout.size(ofValue: address.sun_path) else {
            throw ObservationTransportError.invalidPath
        }
        address.sun_family = sa_family_t(AF_UNIX)
        address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
        withUnsafeMutableBytes(of: &address.sun_path) { buffer in
            buffer.copyBytes(from: bytes + [0])
        }
        return try withUnsafePointer(to: &address) {
            try $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                try body($0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
    }

    static func make() throws -> Int32 {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { throw failure("socket") }
        do {
            try configure(fd)
            var yes: Int32 = 1
            guard setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &yes, socklen_t(MemoryLayout.size(ofValue: yes))) == 0 else {
                throw failure("suppress SIGPIPE")
            }
            return fd
        } catch {
            close(fd)
            throw error
        }
    }

    static func configure(_ fd: Int32) throws {
        // Do not set socket options on accepted readers. On Darwin that can
        // fail with EINVAL after a short-lived client has already disconnected,
        // even though its complete frame is still available to read.
        guard fcntl(fd, F_SETFL, O_NONBLOCK) == 0,
              fcntl(fd, F_SETFD, FD_CLOEXEC) == 0
        else { throw failure("configure socket") }
    }

    static func peerIsCurrentUser(_ fd: Int32) -> Bool {
        var uid: uid_t = 0
        var gid: gid_t = 0
        return getpeereid(fd, &uid, &gid) == 0 && uid == geteuid()
    }

    static func failure(_ operation: String) -> ObservationTransportError {
        .systemCall(operation, errno)
    }

    static func fileInfo(_ path: String) -> stat? {
        var info = stat()
        return lstat(path, &info) == 0 ? info : nil
    }

    static func isPrivate(_ info: stat, type: mode_t) -> Bool {
        info.st_uid == geteuid() && info.st_mode & S_IFMT == type && info.st_mode & 0o077 == 0
    }
}
