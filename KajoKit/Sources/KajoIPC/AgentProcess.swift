import Darwin
import Foundation
import KajoAgents

/// Finds the agent that ran a hook.
enum AgentProcess {
    /// The process that started this one. Agents may run hooks through a shell,
    /// which ends with the hook and so says nothing about the agent.
    static func current() -> Int32? { find(from: getppid(), lookUp: lookUp) }

    static func find(from start: Int32, lookUp: (Int32) -> (name: String, parent: Int32)?) -> Int32? {
        var id = start
        // More shells than this in a row would be no hook of ours.
        for _ in 0..<8 {
            // Process 1 adopts whatever loses its parent, so the agent is gone.
            guard id > 1, let process = lookUp(id) else { return nil }
            guard shells.contains(process.name) else { return id }
            id = process.parent
        }
        return nil
    }

    private static let shells: Set<String> = ["sh", "bash", "zsh", "dash", "fish"]

    private static func lookUp(_ id: Int32) -> (name: String, parent: Int32)? {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(id, PROC_PIDTBSDINFO, 0, &info, size) == size else { return nil }
        let name = withUnsafeBytes(of: info.pbi_comm) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        return (name, Int32(info.pbi_ppid))
    }
}

/// Tells when the process behind a session ends, which is the only sign of an
/// agent that crashed or was killed. macOS reports it, so nothing is polled.
@MainActor
public final class AgentProcessWatcher {
    private let onEnd: (AgentSessionID) -> Void
    private var watched: [AgentSessionID: (process: Int32, source: any DispatchSourceProcess)] = [:]

    public init(onEnd: @escaping (AgentSessionID) -> Void) { self.onEnd = onEnd }

    /// Call for each event. A session resumed elsewhere moves to its new process.
    /// One that is already gone is reported too, just after this returns.
    public func follow(_ event: AgentEvent) {
        let id = event.sessionID
        if event.kind == .sessionEnded { return stop(id) }
        guard let process = event.locator?.processID, process > 1, watched[id]?.process != process else { return }
        stop(id)
        let source = DispatchSource.makeProcessSource(identifier: process, eventMask: .exit, queue: .main)
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.watched[id]?.process == process else { return }
                self.stop(id)
                self.onEnd(id)
            }
        }
        watched[id] = (process, source)
        source.activate()
    }

    private func stop(_ id: AgentSessionID) { watched.removeValue(forKey: id)?.source.cancel() }
}
