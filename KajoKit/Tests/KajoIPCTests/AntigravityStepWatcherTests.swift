import Foundation
import KajoAgents
@testable import KajoIPC
import SQLite3
import Testing

/// Uses a real database in the layout Antigravity writes.
@MainActor @Suite struct AntigravityStepWatcherTests {
    private final class Log { var changes: [String] = [] }

    private final class Rig {
        let id = UUID().uuidString.lowercased()
        let home = FileManager.default.temporaryDirectory.appending(path: "kajo-steps-\(UUID().uuidString)")
        var database: OpaquePointer?

        init() throws {
            try FileManager.default.createDirectory(at: home.appending(path: "conversations"), withIntermediateDirectories: true)
            open()
            run("PRAGMA journal_mode=WAL; CREATE TABLE steps(idx INTEGER PRIMARY KEY, status INTEGER)")
        }

        deinit {
            sqlite3_close(database)
            try? FileManager.default.removeItem(at: home)
        }

        func open() { sqlite3_open(home.appending(path: "conversations/\(id).db").path, &database) }
        func close() { sqlite3_close(database); database = nil }
        func run(_ sql: String) { #expect(sqlite3_exec(database, sql, nil, nil, nil) == SQLITE_OK) }
        func set(_ step: Int, _ status: Int) { run("INSERT OR REPLACE INTO steps VALUES(\(step), \(status))") }

        func message(_ event: String, step: Int? = nil) -> ObservationEnvelope {
            var fields: [String: JSONValue] = [
                "hookEventName": .string(event), "conversationId": .string(id), "rootConversationId": .string(id),
                "transcriptPath": .string(home.path + "/brain/\(id)/.system_generated/logs/transcript_full.jsonl"),
            ]
            if let step { fields["stepIdx"] = .number(Double(step)) }
            return ObservationEnvelope(provider: .antigravity, payload: .object(fields))
        }
    }

    private func watcher(_ log: Log) -> AntigravityStepWatcher {
        AntigravityStepWatcher { message, isWaiting in
            log.changes.append("\(Int(message.payload["stepIdx"]?.numberValue ?? -1)) \(isWaiting)")
        }
    }

    private func expect(_ changes: [String], in log: Log) async throws {
        for _ in 0..<100 where log.changes != changes { try await Task.sleep(for: .milliseconds(20)) }
        #expect(log.changes == changes)
    }

    private func settle() async throws { try await Task.sleep(for: .milliseconds(200)) }

    @Test func tellsWhenACallStartsAndStopsWaiting() async throws {
        let rig = try Rig(), log = Log(), watcher = watcher(log)
        rig.set(2, 2)
        watcher.follow(rig.message("PreToolUse", step: 2))
        try await settle()
        #expect(log.changes.isEmpty)
        rig.set(2, 9)
        try await expect(["2 true"], in: log)
        rig.set(2, 7)
        try await expect(["2 true", "2 false"], in: log)
    }

    @Test func callsMadeTogetherAreToldApart() async throws {
        let rig = try Rig(), log = Log(), watcher = watcher(log)
        for step in [2, 3] {
            rig.set(step, 9)
            watcher.follow(rig.message("PreToolUse", step: step))
        }
        try await expect(["2 true", "3 true"], in: log)
        rig.set(3, 2)
        try await expect(["2 true", "3 true", "3 false"], in: log)
    }

    /// Antigravity closes the conversation if the user takes long to answer.
    @Test func survivesTheDatabaseBeingClosedMeanwhile() async throws {
        let rig = try Rig(), log = Log(), watcher = watcher(log)
        rig.set(2, 9)
        watcher.follow(rig.message("PreToolUse", step: 2))
        try await expect(["2 true"], in: log)
        rig.close()
        try await settle()
        #expect(log.changes == ["2 true"])
        rig.open()
        rig.set(2, 2)
        try await expect(["2 true", "2 false"], in: log)
    }

    @Test(arguments: ["PostToolUse", "PreInvocation", "Stop"]) func stopsWithTheCall(event: String) async throws {
        let rig = try Rig(), log = Log(), watcher = watcher(log)
        rig.set(2, 2)
        watcher.follow(rig.message("PreToolUse", step: 2))
        watcher.follow(rig.message(event, step: 2))
        rig.set(2, 9)
        try await settle()
        #expect(log.changes.isEmpty)
    }

    @Test func anUnknownFormatIsNotWaiting() async throws {
        let rig = try Rig(), log = Log(), watcher = watcher(log)
        rig.run("DROP TABLE steps")
        watcher.follow(rig.message("PreToolUse", step: 2))
        try await settle()
        #expect(log.changes.isEmpty)
    }

    @Test func onlyRealIdentifiersBecomePaths() {
        let id = "ed90ab60-1f65-41fd-92aa-ee479acd70db"
        #expect(AntigravityStepWatcher.database(for: id, transcript: "/a/brain/x/y") == "/a/conversations/\(id).db")
        #expect(AntigravityStepWatcher.database(for: "../../x", transcript: "/a/brain/x/y") == nil)
        #expect(AntigravityStepWatcher.database(for: id, transcript: "/a/x") == nil)
        #expect(AntigravityStepWatcher.database(for: id, transcript: nil) == nil)
    }
}
