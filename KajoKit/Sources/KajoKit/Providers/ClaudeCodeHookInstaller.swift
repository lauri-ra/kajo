import Foundation

/// Installs, inspects, repairs, and removes Kajo's observation hooks in a Claude
/// Code `settings.json` file without disturbing unrelated settings or user hooks.
public enum ClaudeCodeHookInstaller {

    /// Lifecycle hooks consumed by `ClaudeCodeIngest`.
    public static let observedEvents: [String] = [
        "SessionStart",
        "UserPromptSubmit",
        "PreToolUse",
        "PostToolUse",
        "PermissionRequest",
        "Notification",
        "Stop",
        "SessionEnd",
    ]

    public enum Health: Equatable, Sendable {
        case notInstalled
        case installed
        case outdated
        case invalidConfiguration
    }

    public enum Error: Swift.Error, Equatable, Sendable {
        case invalidExecutablePath
        case invalidConfiguration
    }

    public static var defaultSettingsURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appending(path: ".claude/settings.json")
    }

    public static func backupURL(for settingsURL: URL) -> URL {
        URL(filePath: settingsURL.path(percentEncoded: false) + ".kajo-backup")
    }

    public static func command(forExecutablePath executablePath: String) throws -> String {
        guard executablePath.hasPrefix("/"),
              !executablePath.contains("\0"),
              !executablePath.contains("\n"),
              !executablePath.contains("\r")
        else {
            throw Error.invalidExecutablePath
        }
        return "\(shellQuoted(executablePath)) --provider \(AgentProvider.claudeCode.rawValue)"
    }

    public static func health(
        at settingsURL: URL = defaultSettingsURL,
        executablePath: String
    ) -> Health {
        let data: Data
        do {
            data = try Data(contentsOf: settingsURL)
        } catch where isNoSuchFile(error) {
            return .notInstalled
        } catch {
            return .invalidConfiguration
        }

        guard let root = try? parseRootObject(data) else {
            return .invalidConfiguration
        }
        guard let hooks = root["hooks"] as? [String: Any] else {
            return .notInstalled
        }

        let expectedCommand = try? command(forExecutablePath: executablePath)
        let observedSet = Set(observedEvents)
        var totalKajoHandlers = 0
        var matchingObservedEvents = 0

        for (eventName, rawGroups) in hooks {
            let groups = (rawGroups as? [[String: Any]]) ?? []
            var eventKajoCount = 0
            var eventMatchesExpected = false

            for group in groups {
                let isWildcard = (group["matcher"] as? String) == ""
                let handlers = (group["hooks"] as? [[String: Any]]) ?? []
                for handler in handlers where isKajoClaudeCodeHandler(handler) {
                    totalKajoHandlers += 1
                    eventKajoCount += 1
                    if let expectedCommand,
                       isWildcard,
                       isExactDesiredHandler(handler, expectedCommand: expectedCommand) {
                        eventMatchesExpected = true
                    }
                }
            }

            if observedSet.contains(eventName), eventKajoCount == 1, eventMatchesExpected {
                matchingObservedEvents += 1
            }
        }

        if totalKajoHandlers == 0 {
            return .notInstalled
        }
        if matchingObservedEvents == observedEvents.count && totalKajoHandlers == observedEvents.count {
            return .installed
        }
        return .outdated
    }

    public static func install(
        at settingsURL: URL = defaultSettingsURL,
        executablePath: String
    ) throws {
        let expectedCommand = try command(forExecutablePath: executablePath)
        let existingData = try readExistingDataIfPresent(at: settingsURL)
        var root = try existingData.map(parseRootObject) ?? [:]

        guard mergeHooks(into: &root, expectedCommand: expectedCommand) else { return }

        if let existingData {
            try existingData.write(to: backupURL(for: settingsURL), options: .atomic)
        }
        try writeRootObject(root, to: settingsURL, existingFileExists: existingData != nil)
    }

    public static func uninstall(
        at settingsURL: URL = defaultSettingsURL
    ) throws {
        guard let existingData = try readExistingDataIfPresent(at: settingsURL) else { return }
        var root = try parseRootObject(existingData)

        guard removeHooks(from: &root) else { return }

        try existingData.write(to: backupURL(for: settingsURL), options: .atomic)
        try writeRootObject(root, to: settingsURL, existingFileExists: true)
    }
}

// MARK: - Merging and removal

private extension ClaudeCodeHookInstaller {

    static func mergeHooks(into root: inout [String: Any], expectedCommand: String) -> Bool {
        var hooks = (root["hooks"] as? [String: Any]) ?? [:]
        var changed = root["hooks"] == nil
        let observedSet = Set(observedEvents)

        for eventName in Array(hooks.keys) where !observedSet.contains(eventName) {
            var groups = (hooks[eventName] as? [[String: Any]]) ?? []
            if stripKajoHandlers(from: &groups) {
                changed = true
                if groups.isEmpty {
                    hooks.removeValue(forKey: eventName)
                } else {
                    hooks[eventName] = groups
                }
            }
        }

        let desiredHandler: [String: Any] = [
            "type": "command",
            "command": expectedCommand,
        ]

        for eventName in observedEvents {
            let existingGroups = (hooks[eventName] as? [[String: Any]]) ?? []
            var updatedGroups: [[String: Any]] = []
            var placedKajoHandler = false

            for var group in existingGroups {
                let isWildcard = (group["matcher"] as? String) == ""
                let handlers = (group["hooks"] as? [[String: Any]]) ?? []
                var updatedHandlers: [[String: Any]] = []
                var groupHadKajo = false

                for handler in handlers {
                    if isKajoClaudeCodeHandler(handler) {
                        groupHadKajo = true
                        if isWildcard && !placedKajoHandler {
                            placedKajoHandler = true
                            if !isExactDesiredHandler(handler, expectedCommand: expectedCommand) {
                                changed = true
                            }
                            updatedHandlers.append(desiredHandler)
                        } else {
                            changed = true
                        }
                    } else {
                        updatedHandlers.append(handler)
                    }
                }

                if groupHadKajo && updatedHandlers.isEmpty {
                    changed = true
                } else {
                    group["hooks"] = updatedHandlers
                    updatedGroups.append(group)
                }
            }

            if !placedKajoHandler {
                changed = true
                updatedGroups.append([
                    "matcher": "",
                    "hooks": [desiredHandler],
                ])
            }

            hooks[eventName] = updatedGroups
        }

        root["hooks"] = hooks
        return changed
    }

    static func removeHooks(from root: inout [String: Any]) -> Bool {
        guard var hooks = root["hooks"] as? [String: Any] else { return false }
        var changed = false

        for eventName in Array(hooks.keys) {
            var groups = (hooks[eventName] as? [[String: Any]]) ?? []
            if stripKajoHandlers(from: &groups) {
                changed = true
                if groups.isEmpty {
                    hooks.removeValue(forKey: eventName)
                } else {
                    hooks[eventName] = groups
                }
            }
        }

        if changed {
            if hooks.isEmpty {
                root.removeValue(forKey: "hooks")
            } else {
                root["hooks"] = hooks
            }
        }
        return changed
    }

    static func stripKajoHandlers(from groups: inout [[String: Any]]) -> Bool {
        var changed = false
        var keptGroups: [[String: Any]] = []

        for var group in groups {
            let handlers = (group["hooks"] as? [[String: Any]]) ?? []
            var keptHandlers: [[String: Any]] = []
            var groupHadKajo = false

            for handler in handlers {
                if isKajoClaudeCodeHandler(handler) {
                    groupHadKajo = true
                    changed = true
                } else {
                    keptHandlers.append(handler)
                }
            }

            if !(groupHadKajo && keptHandlers.isEmpty) {
                group["hooks"] = keptHandlers
                keptGroups.append(group)
            }
        }

        groups = keptGroups
        return changed
    }
}

// MARK: - Command identification and JSON validation

private extension ClaudeCodeHookInstaller {

    static func isKajoClaudeCodeHandler(_ handler: [String: Any]) -> Bool {
        guard (handler["type"] as? String) == "command",
              let command = handler["command"] as? String
        else { return false }
        return isKajoClaudeCodeCommand(command)
    }

    static func isExactDesiredHandler(_ handler: [String: Any], expectedCommand: String) -> Bool {
        handler.count == 2
            && (handler["type"] as? String) == "command"
            && (handler["command"] as? String) == expectedCommand
    }

    /// Identifies Kajo's hook command without custom JSON keys, which Claude
    /// Code's settings validator rejects. Compound shell pipelines are left alone
    /// so a user script wrapping `kajo-observe` is never overwritten.
    static func isKajoClaudeCodeCommand(_ command: String) -> Bool {
        let words = shellWords(command)
        guard let executable = words.first,
              URL(filePath: executable).lastPathComponent == "kajo-observe"
        else { return false }

        for index in words.indices.dropFirst().dropLast() {
            if words[index] == "--provider", words[index + 1] == AgentProvider.claudeCode.rawValue {
                return true
            }
        }
        return false
    }

    static func shellQuoted(_ path: String) -> String {
        let safe = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789/._-+@")
        if path.unicodeScalars.allSatisfy({ safe.contains($0) }) {
            return path
        }
        return "'" + path.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    static func shellWords(_ command: String) -> [String] {
        var words: [String] = []
        var current = ""
        var inToken = false
        var quote: Character?
        var iterator = command.makeIterator()

        while let character = iterator.next() {
            if let activeQuote = quote {
                if character == activeQuote {
                    quote = nil
                } else if activeQuote == "\"", character == "\\", let escaped = iterator.next() {
                    current.append(escaped)
                } else {
                    current.append(character)
                }
            } else if character == "'" || character == "\"" {
                inToken = true
                quote = character
            } else if character == "\\" {
                inToken = true
                guard let escaped = iterator.next() else { return [] }
                current.append(escaped)
            } else if character == ";" || character == "|" || character == "&" {
                return []
            } else if character.isWhitespace {
                if inToken {
                    words.append(current)
                    current = ""
                    inToken = false
                }
            } else {
                inToken = true
                current.append(character)
            }
        }

        if quote != nil { return [] }
        if inToken { words.append(current) }
        return words
    }

    static func parseRootObject(_ data: Data) throws -> [String: Any] {
        guard !data.isEmpty,
              let json = try? JSONSerialization.jsonObject(with: data),
              let root = json as? [String: Any]
        else {
            throw Error.invalidConfiguration
        }

        if let rawHooks = root["hooks"] {
            guard let hooks = rawHooks as? [String: Any] else {
                throw Error.invalidConfiguration
            }
            for rawGroups in hooks.values {
                guard let groups = rawGroups as? [[String: Any]] else {
                    throw Error.invalidConfiguration
                }
                for group in groups {
                    if let matcher = group["matcher"], !(matcher is String) {
                        throw Error.invalidConfiguration
                    }
                    guard group["hooks"] is [[String: Any]] else {
                        throw Error.invalidConfiguration
                    }
                }
            }
        }

        return root
    }

    static func readExistingDataIfPresent(at settingsURL: URL) throws -> Data? {
        do {
            return try Data(contentsOf: settingsURL)
        } catch where isNoSuchFile(error) {
            return nil
        }
    }

    static func writeRootObject(_ root: [String: Any], to settingsURL: URL, existingFileExists: Bool) throws {
        let path = settingsURL.path(percentEncoded: false)
        let permissions: NSNumber? = existingFileExists
            ? (try? FileManager.default.attributesOfItem(atPath: path))?[.posixPermissions] as? NSNumber
            : nil

        var output: Data
        if root.isEmpty {
            output = Data("{}\n".utf8)
        } else {
            output = try JSONSerialization.data(
                withJSONObject: root,
                options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            )
            output.append(0x0A)
        }

        try FileManager.default.createDirectory(
            at: settingsURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        // An atomic write replaces the file at its path. Writing to a link would
        // swap the link for a plain file and detach a dotfiles-managed config.
        try output.write(to: settingsURL.resolvingSymlinksInPath(), options: .atomic)
        if let permissions {
            try? FileManager.default.setAttributes([.posixPermissions: permissions], ofItemAtPath: path)
        }
    }

    static func isNoSuchFile(_ error: any Swift.Error) -> Bool {
        if let cocoa = error as? CocoaError, cocoa.code == .fileReadNoSuchFile {
            return true
        }
        let nsError = error as NSError
        return nsError.domain == NSPOSIXErrorDomain && nsError.code == ENOENT
    }
}
