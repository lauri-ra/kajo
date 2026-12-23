import Foundation
import KajoAgents
@testable import KajoIPC
import Testing

@Suite struct AgentProcessTests {
    private let table: [Int32: (name: String, parent: Int32)] = [
        10: ("claude", 1), 11: ("zsh", 10), 12: ("sh", 11), 20: ("zsh", 1), 30: ("sh", 30),
    ]

    @Test func skipsTheShellsBetweenTheHookAndTheAgent() {
        #expect(AgentProcess.find(from: 10) { table[$0] } == 10)
        #expect(AgentProcess.find(from: 12) { table[$0] } == 10)
    }

    @Test func anAgentThatIsGoneIsNotGuessed() {
        #expect(AgentProcess.find(from: 20) { table[$0] } == nil)
        #expect(AgentProcess.find(from: 30) { table[$0] } == nil)
        #expect(AgentProcess.find(from: 99) { table[$0] } == nil)
        #expect(AgentProcess.find(from: 1) { table[$0] } == nil)
    }

    @Test func readsRealProcesses() { #expect(AgentProcess.current() != nil) }
}

@MainActor @Suite struct AgentProcessWatcherTests {
    private final class Log { var ended: [AgentSessionID] = [] }
    private let id = AgentSessionID(provider: .claudeCode, providerSessionID: "a")

    private func start() throws -> Process {
        let process = Process()
        process.executableURL = URL(filePath: "/bin/sleep")
        process.arguments = ["30"]
        try process.run()
        return process
    }

    private func event(_ kind: AgentEventKind, _ process: Process) -> AgentEvent {
        AgentEvent(sessionID: id, kind: kind, occurredAt: .now,
                   locator: SessionLocator(processID: process.processIdentifier))
    }

    private func wait(for log: Log) async throws {
        for _ in 0..<100 where log.ended.isEmpty { try await Task.sleep(for: .milliseconds(20)) }
    }

    @Test func aKilledAgentIsReportedOnce() async throws {
        let log = Log(), agent = try start()
        let watcher = AgentProcessWatcher { log.ended.append($0) }
        watcher.follow(event(.turnStarted, agent))
        watcher.follow(event(.activityStarted, agent))
        try await Task.sleep(for: .milliseconds(50))
        #expect(log.ended.isEmpty)
        kill(agent.processIdentifier, SIGKILL)
        try await wait(for: log)
        try await Task.sleep(for: .milliseconds(50))
        #expect(log.ended == [id])
    }

    @Test func anAgentGoneBeforeItsEventArrivesIsReported() async throws {
        let log = Log(), agent = try start()
        let watcher = AgentProcessWatcher { log.ended.append($0) }
        agent.terminate()
        agent.waitUntilExit()
        watcher.follow(event(.activityStarted, agent))
        try await wait(for: log)
        #expect(log.ended == [id])
    }

    @Test func endingNormallyOrMovingToANewProcessIsNotACrash() async throws {
        let log = Log(), first = try start(), second = try start()
        let watcher = AgentProcessWatcher { log.ended.append($0) }
        watcher.follow(event(.turnStarted, first))
        watcher.follow(event(.sessionStarted, second))
        first.terminate()
        first.waitUntilExit()
        try await Task.sleep(for: .milliseconds(100))
        #expect(log.ended.isEmpty)
        watcher.follow(event(.sessionEnded, second))
        second.terminate()
        second.waitUntilExit()
        try await Task.sleep(for: .milliseconds(100))
        #expect(log.ended.isEmpty)
    }
}
