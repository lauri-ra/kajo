import Foundation
import KajoAgents
import Testing

@Suite("Agent hook installer")
struct AgentHookInstallerTests {

    private let binaryV1 = "/Applications/Kajo.app/Contents/Helpers/kajo-observe"
    private let binaryWithSpaces = "/Users/dev/Library/Application Support/com.lauri-ra.Kajo/O'Reilly/kajo-observe"

    @Test func installsIntoMissingFileAndCreatesParentDirectoryWithoutBackup() throws {
        let workspace = try TempDirectory()
        let settingsURL = workspace.url.appending(path: ".claude/settings.json")
        let backupURL = AgentHookInstaller.backupURL(for: settingsURL)

        #expect(AgentHookInstaller.claudeCode.health(at: settingsURL, executablePath: binaryWithSpaces) == .notInstalled)

        try AgentHookInstaller.claudeCode.install(at: settingsURL, executablePath: binaryWithSpaces)

        #expect(AgentHookInstaller.claudeCode.health(at: settingsURL, executablePath: binaryWithSpaces) == .installed)
        #expect(!FileManager.default.fileExists(atPath: backupURL.path(percentEncoded: false)))

        let root = try readJSON(at: settingsURL)
        let hooks = try #require(root["hooks"] as? [String: Any])
        #expect(Set(hooks.keys) == Set(AgentHookInstaller.claudeCode.observedEvents))

        let expectedCommand = try AgentHookInstaller.claudeCode.command(forExecutablePath: binaryWithSpaces)
        #expect(expectedCommand == "'/Users/dev/Library/Application Support/com.lauri-ra.Kajo/O'\\''Reilly/kajo-observe' --provider claudeCode")

        for event in AgentHookInstaller.claudeCode.observedEvents {
            let groups = try #require(hooks[event] as? [[String: Any]])
            #expect(groups.count == 1)
            #expect(groups.first?["matcher"] as? String == "")
            let handlers = try #require(groups.first?["hooks"] as? [[String: Any]])
            #expect(handlers.count == 1)
            #expect(handlers.first?["type"] as? String == "command")
            #expect(handlers.first?["command"] as? String == expectedCommand)
        }
    }

    @Test func codexHooksGoAfterTheUsersOwn() throws {
        let workspace = try TempDirectory()
        let url = workspace.url.appending(path: "hooks.json")
        let own = #"{"hooks":{"PreToolUse":[{"matcher":"Bash","hooks":[{"type":"command","command":"check","timeout":5}]}]}}"#
        try Data(own.utf8).write(to: url)
        try AgentHookInstaller.codex.install(at: url, executablePath: binaryV1)
        #expect(AgentHookInstaller.codex.health(at: url, executablePath: binaryV1) == .installed)
        let hooks = try #require(try readJSON(at: url)["hooks"] as? [String: Any])
        #expect(Set(hooks.keys) == Set(AgentHookInstaller.codex.observedEvents))
        let commands = try #require(hooks["PreToolUse"] as? [[String: Any]]).compactMap {
            ($0["hooks"] as? [[String: Any]])?.first?["command"] as? String
        }
        #expect(commands == ["check", binaryV1 + " --provider codex"])

        try AgentHookInstaller.codex.uninstall(at: url)
        let left = try #require(try readJSON(at: url)["hooks"] as? [String: Any])
        #expect(Set(left.keys) == ["PreToolUse"])
    }

    /// Gemini keeps its sign-in choice in the same file.
    @Test func geminiSettingsSurviveInstallAndUninstall() throws {
        let workspace = try TempDirectory()
        let url = workspace.url.appending(path: "settings.json")
        try Data(#"{"security":{"auth":{"selectedType":"oauth-personal"}}}"#.utf8).write(to: url)
        let before = try readJSON(at: url) as NSDictionary
        try AgentHookInstaller.gemini.install(at: url, executablePath: binaryV1)
        #expect(AgentHookInstaller.gemini.health(at: url, executablePath: binaryV1) == .installed)
        #expect(try readJSON(at: url)["security"] as? NSDictionary == before["security"] as? NSDictionary)
        try AgentHookInstaller.gemini.uninstall(at: url)
        #expect(try readJSON(at: url) as NSDictionary == before)
    }

    @Test func antigravityHooksAreASetOfTheirOwn() throws {
        let installer = AgentHookInstaller.antigravity
        let workspace = try TempDirectory()
        let url = workspace.url.appending(path: "hooks.json")
        try Data(#"{"hooks":{"Stop":[{"command":"mine"}]}}"#.utf8).write(to: url)
        let before = try readJSON(at: url) as NSDictionary
        #expect(installer.health(at: url, executablePath: binaryV1) == .notInstalled)
        try installer.install(at: url, executablePath: binaryV1)
        #expect(installer.health(at: url, executablePath: binaryV1) == .installed)
        #expect(installer.health(at: url, executablePath: binaryWithSpaces) == .outdated)

        let set = try #require(try readJSON(at: url)["kajo"] as? [String: [[String: Any]]])
        #expect(Set(set.keys) == Set(installer.observedEvents))
        #expect(set["Stop"]?.first?["command"] as? String == binaryV1 + " --provider antigravity")
        #expect((set["PreToolUse"]?.first?["hooks"] as? [[String: Any]])?.count == 1)

        try installer.uninstall(at: url)
        #expect(try readJSON(at: url) as NSDictionary == before)
    }

    @Test func preservesExistingSettingsAndUserHooksAcrossInstallAndUninstall() throws {
        let workspace = try TempDirectory()
        let settingsURL = workspace.url.appending(path: "settings.json")

        let initial = """
        {
          "cleanupPeriodDays": 30,
          "env": {
            "PROJECT_PATH": "/Users/dev/Personal/kajo"
          },
          "includeCoAuthoredBy": false,
          "model": "opus",
          "hooks": {
            "PreToolUse": [
              {
                "matcher": "Bash",
                "hooks": [
                  {
                    "type": "command",
                    "command": "/usr/local/bin/validate-bash.sh",
                    "timeout": 15
                  }
                ]
              }
            ],
            "Stop": [
              {
                "hooks": [
                  {
                    "type": "command",
                    "command": "echo kajo-observe --provider claudeCode"
                  },
                  {
                    "type": "command",
                    "command": "/path/to/kajo-observe --provider claudeCode && /usr/local/bin/notify.sh"
                  }
                ]
              }
            ],
            "SubagentStop": [
              {
                "matcher": "",
                "hooks": [
                  {
                    "type": "command",
                    "command": "/usr/local/bin/subagent-log.sh"
                  }
                ]
              }
            ]
          }
        }
        """
        try Data(initial.utf8).write(to: settingsURL)

        #expect(AgentHookInstaller.claudeCode.health(at: settingsURL, executablePath: binaryV1) == .notInstalled)

        try AgentHookInstaller.claudeCode.install(at: settingsURL, executablePath: binaryV1)
        #expect(AgentHookInstaller.claudeCode.health(at: settingsURL, executablePath: binaryV1) == .installed)

        let installedText = try String(contentsOf: settingsURL, encoding: .utf8)
        #expect(installedText.contains("\"/Users/dev/Personal/kajo\""))

        let installed = try readJSON(at: settingsURL)
        #expect(installed["model"] as? String == "opus")
        #expect(installed["cleanupPeriodDays"] as? Int == 30)
        #expect(installed["includeCoAuthoredBy"] as? Bool == false)
        #expect((installed["env"] as? [String: String])?["PROJECT_PATH"] == "/Users/dev/Personal/kajo")

        let installedHooks = try #require(installed["hooks"] as? [String: Any])
        let preToolGroups = try #require(installedHooks["PreToolUse"] as? [[String: Any]])
        #expect(preToolGroups.count == 2)
        #expect(preToolGroups[0]["matcher"] as? String == "Bash")
        #expect(preToolGroups[1]["matcher"] as? String == "")

        let stopGroups = try #require(installedHooks["Stop"] as? [[String: Any]])
        #expect(stopGroups.count == 2)
        #expect((stopGroups[0]["hooks"] as? [[String: Any]])?.count == 2)

        try AgentHookInstaller.claudeCode.uninstall(at: settingsURL)
        #expect(AgentHookInstaller.claudeCode.health(at: settingsURL, executablePath: binaryV1) == .notInstalled)

        let uninstalled = try readJSON(at: settingsURL)
        let original = try #require(JSONSerialization.jsonObject(with: Data(initial.utf8)) as? NSDictionary)
        #expect(NSDictionary(dictionary: uninstalled) == original)
    }

    @Test func idempotentInstallAndCommandPathRepairPreserveBackups() throws {
        let workspace = try TempDirectory()
        let settingsURL = workspace.url.appending(path: "settings.json")
        let backupURL = AgentHookInstaller.backupURL(for: settingsURL)

        let originalBytes = Data("{\n  \"model\": \"sonnet\"\n}\n".utf8)
        try originalBytes.write(to: settingsURL)

        try AgentHookInstaller.claudeCode.install(at: settingsURL, executablePath: binaryV1)
        let firstInstalledBytes = try Data(contentsOf: settingsURL)
        #expect(try Data(contentsOf: backupURL) == originalBytes)
        #expect(AgentHookInstaller.claudeCode.health(at: settingsURL, executablePath: binaryV1) == .installed)

        // Second install with the same path is a no-op and does not overwrite the original backup.
        try AgentHookInstaller.claudeCode.install(at: settingsURL, executablePath: binaryV1)
        #expect(try Data(contentsOf: settingsURL) == firstInstalledBytes)
        #expect(try Data(contentsOf: backupURL) == originalBytes)

        // Moving the binary marks health as outdated and repairs entries in place.
        #expect(AgentHookInstaller.claudeCode.health(at: settingsURL, executablePath: binaryWithSpaces) == .outdated)
        try AgentHookInstaller.claudeCode.install(at: settingsURL, executablePath: binaryWithSpaces)
        #expect(AgentHookInstaller.claudeCode.health(at: settingsURL, executablePath: binaryWithSpaces) == .installed)
        #expect(try Data(contentsOf: backupURL) == firstInstalledBytes)

        let repaired = try readJSON(at: settingsURL)
        let hooks = try #require(repaired["hooks"] as? [String: Any])
        let expectedCommand = try AgentHookInstaller.claudeCode.command(forExecutablePath: binaryWithSpaces)
        for event in AgentHookInstaller.claudeCode.observedEvents {
            let groups = try #require(hooks[event] as? [[String: Any]])
            #expect(groups.count == 1)
            let handlers = try #require(groups.first?["hooks"] as? [[String: Any]])
            #expect(handlers.count == 1)
            #expect(handlers.first?["command"] as? String == expectedCommand)
        }
    }

    @Test func detectsAndRepairsPartialMisplacedDuplicateAndStrayHooks() throws {
        let workspace = try TempDirectory()
        let settingsURL = workspace.url.appending(path: "settings.json")
        let command = try AgentHookInstaller.claudeCode.command(forExecutablePath: binaryV1)

        try AgentHookInstaller.claudeCode.install(at: settingsURL, executablePath: binaryV1)

        // 1. Missing one observed event -> outdated -> repaired.
        var root = try readJSON(at: settingsURL)
        var hooks = try #require(root["hooks"] as? [String: Any])
        hooks.removeValue(forKey: "Notification")
        root["hooks"] = hooks
        try writeRawJSON(root, to: settingsURL)
        #expect(AgentHookInstaller.claudeCode.health(at: settingsURL, executablePath: binaryV1) == .outdated)
        try AgentHookInstaller.claudeCode.install(at: settingsURL, executablePath: binaryV1)
        #expect(AgentHookInstaller.claudeCode.health(at: settingsURL, executablePath: binaryV1) == .installed)

        // 2. Misplaced matcher + duplicate Kajo entry + stray unobserved event -> outdated -> repaired.
        root = try readJSON(at: settingsURL)
        hooks = try #require(root["hooks"] as? [String: Any])
        hooks["PreToolUse"] = [
            [
                "matcher": "Bash",
                "hooks": [
                    ["type": "command", "command": command],
                    ["type": "command", "command": "/usr/local/bin/keep-me.sh"],
                ],
            ],
        ]
        hooks["Stop"] = [
            ["matcher": "", "hooks": [["type": "command", "command": command]]],
            ["matcher": "", "hooks": [["type": "command", "command": command]]],
        ]
        hooks["SubagentStop"] = [
            ["matcher": "", "hooks": [["type": "command", "command": command]]],
        ]
        root["hooks"] = hooks
        try writeRawJSON(root, to: settingsURL)

        #expect(AgentHookInstaller.claudeCode.health(at: settingsURL, executablePath: binaryV1) == .outdated)

        try AgentHookInstaller.claudeCode.install(at: settingsURL, executablePath: binaryV1)
        #expect(AgentHookInstaller.claudeCode.health(at: settingsURL, executablePath: binaryV1) == .installed)

        let repairedHooks = try #require(try readJSON(at: settingsURL)["hooks"] as? [String: Any])
        #expect(repairedHooks["SubagentStop"] == nil)

        let preToolGroups = try #require(repairedHooks["PreToolUse"] as? [[String: Any]])
        #expect(preToolGroups.count == 2)
        let bashHandlers = try #require(preToolGroups[0]["hooks"] as? [[String: Any]])
        #expect(bashHandlers.count == 1)
        #expect(bashHandlers[0]["command"] as? String == "/usr/local/bin/keep-me.sh")

        let stopGroups = try #require(repairedHooks["Stop"] as? [[String: Any]])
        #expect(stopGroups.count == 1)
    }

    @Test(arguments: [
        "",
        "{malformed json",
        #"{"a": 1} trailing"#,
        "[]",
        "42",
        #"{"hooks": null}"#,
        #"{"hooks": "disabled"}"#,
        #"{"hooks": []}"#,
        #"{"hooks": {"SessionStart": "echo hi"}}"#,
        #"{"hooks": {"SessionStart": [{"matcher": 123, "hooks": []}]}}"#,
        #"{"hooks": {"SessionStart": [{"matcher": "", "hooks": "bad"}]}}"#,
        #"{"hooks": {"SessionStart": [{"matcher": "", "hooks": ["bad"]}]}}"#,
    ])
    func rejectsMalformedConfigurationWithoutModifyingOrBackingUp(raw: String) throws {
        let workspace = try TempDirectory()
        let settingsURL = workspace.url.appending(path: "settings.json")
        let backupURL = AgentHookInstaller.backupURL(for: settingsURL)
        let original = Data(raw.utf8)
        try original.write(to: settingsURL)

        #expect(AgentHookInstaller.claudeCode.health(at: settingsURL, executablePath: binaryV1) == .invalidConfiguration)
        #expect(throws: AgentHookInstaller.Error.invalidConfiguration) {
            try AgentHookInstaller.claudeCode.install(at: settingsURL, executablePath: binaryV1)
        }
        #expect(throws: AgentHookInstaller.Error.invalidConfiguration) {
            try AgentHookInstaller.claudeCode.uninstall(at: settingsURL)
        }

        #expect(try Data(contentsOf: settingsURL) == original)
        #expect(!FileManager.default.fileExists(atPath: backupURL.path(percentEncoded: false)))
    }

    @Test(arguments: ["", "relative/kajo-observe", "/bad\npath/kajo-observe", "/bad\0path/kajo-observe"])
    func rejectsInvalidExecutablePaths(path: String) throws {
        let workspace = try TempDirectory()
        let settingsURL = workspace.url.appending(path: "settings.json")

        #expect(throws: AgentHookInstaller.Error.invalidExecutablePath) {
            _ = try AgentHookInstaller.claudeCode.command(forExecutablePath: path)
        }
        #expect(throws: AgentHookInstaller.Error.invalidExecutablePath) {
            try AgentHookInstaller.claudeCode.install(at: settingsURL, executablePath: path)
        }
        #expect(!FileManager.default.fileExists(atPath: settingsURL.path(percentEncoded: false)))
    }

    @Test func cleanUninstallBacksUpPrunesEmptyHooksAndPreservesPermissions() throws {
        let workspace = try TempDirectory()
        let settingsURL = workspace.url.appending(path: "settings.json")
        let backupURL = AgentHookInstaller.backupURL(for: settingsURL)

        // Uninstalling a missing file does nothing.
        try AgentHookInstaller.claudeCode.uninstall(at: settingsURL)
        #expect(!FileManager.default.fileExists(atPath: settingsURL.path(percentEncoded: false)))
        #expect(!FileManager.default.fileExists(atPath: backupURL.path(percentEncoded: false)))

        try AgentHookInstaller.claudeCode.install(at: settingsURL, executablePath: binaryV1)
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o600],
            ofItemAtPath: settingsURL.path(percentEncoded: false)
        )
        let installedBytes = try Data(contentsOf: settingsURL)

        try AgentHookInstaller.claudeCode.uninstall(at: settingsURL)

        #expect(AgentHookInstaller.claudeCode.health(at: settingsURL, executablePath: binaryV1) == .notInstalled)
        #expect(try Data(contentsOf: backupURL) == installedBytes)
        #expect(try String(contentsOf: settingsURL, encoding: .utf8) == "{}\n")

        let attributes = try FileManager.default.attributesOfItem(atPath: settingsURL.path(percentEncoded: false))
        #expect((attributes[.posixPermissions] as? NSNumber)?.intValue == 0o600)
    }

    @Test func writesThroughSymlinkedSettings() throws {
        let workspace = try TempDirectory()
        let targetURL = workspace.url.appending(path: "dotfiles.json")
        let settingsURL = workspace.url.appending(path: "settings.json")
        try Data("{}".utf8).write(to: targetURL)
        try FileManager.default.createSymbolicLink(at: settingsURL, withDestinationURL: targetURL)

        try AgentHookInstaller.claudeCode.install(at: settingsURL, executablePath: binaryV1)

        let attributes = try FileManager.default.attributesOfItem(atPath: settingsURL.path(percentEncoded: false))
        #expect(attributes[.type] as? FileAttributeType == .typeSymbolicLink)
        #expect(AgentHookInstaller.claudeCode.health(at: targetURL, executablePath: binaryV1) == .installed)
    }

    private func readJSON(at url: URL) throws -> [String: Any] {
        let data = try Data(contentsOf: url)
        return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    private func writeRawJSON(_ root: [String: Any], to url: URL) throws {
        let data = try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys])
        try data.write(to: url)
    }
}

private final class TempDirectory {
    let url: URL

    init() throws {
        url = FileManager.default.temporaryDirectory
            .appending(path: "kajo-claude-hooks-" + UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    deinit {
        try? FileManager.default.removeItem(at: url)
    }
}
