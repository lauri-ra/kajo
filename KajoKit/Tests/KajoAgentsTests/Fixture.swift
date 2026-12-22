import Foundation

import KajoAgents

/// Reads the captured provider payloads in `Tests/Fixtures/`.
///
/// The path is derived from this file's own location rather than from
/// `Bundle.module`, because the fixtures deliberately sit outside the test
/// target's directory: SwiftPM only treats files inside a target as resources, so
/// keeping them out means `Package.swift` needs no resource declaration and no
/// unhandled-file warning appears.
enum Fixture {
    static let claudeCodeDirectory = URL(filePath: #filePath)
        .deletingLastPathComponent()  // KajoAgentsTests
        .deletingLastPathComponent()  // Tests
        .appending(path: "Fixtures/ClaudeCode")

    static func data(_ name: String) throws -> Data {
        try Data(contentsOf: claudeCodeDirectory.appending(path: name))
    }

    /// Every Claude Code fixture on disk, sorted so failures name the same file
    /// run to run. Discovered rather than listed, so a newly captured payload is
    /// covered by the decoding tests without anyone editing them.
    static func claudeCodeNames() throws -> [String] {
        try FileManager.default
            .contentsOfDirectory(atPath: claudeCodeDirectory.path(percentEncoded: false))
            .filter { $0.hasSuffix(".json") }
            .sorted()
    }

    static func claudeCodePayload(_ name: String) throws -> ClaudeCodeHookPayload {
        try JSONDecoder().decode(ClaudeCodeHookPayload.self, from: data(name))
    }
}
