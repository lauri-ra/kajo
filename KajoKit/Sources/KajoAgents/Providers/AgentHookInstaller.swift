import Foundation

/// Installs, inspects, repairs, and removes Kajo's observation hooks in an
/// agent's configuration file without disturbing unrelated settings or user hooks.
///
/// All but Antigravity share the format. New hooks go last, because Codex
/// remembers which hooks the user trusts by their position.
public struct AgentHookInstaller: Sendable {
    public let provider: AgentProvider

    /// The hooks the provider's ingest consumes.
    public let observedEvents: [String]

    /// Relative to the home directory.
    public let settingsPath: String

    /// Antigravity's file holds named sets of hooks, so Kajo has one of its own
    /// there. The others list everyone's hooks together under each event.
    private var hasOwnSet: Bool { provider == .antigravity }
    private static let ownSet = "kajo"

    public static let claudeCode = AgentHookInstaller(
        provider: .claudeCode,
        observedEvents: ["SessionStart", "UserPromptSubmit", "PreToolUse", "PostToolUse",
                         "PermissionRequest", "Notification", "Stop", "SessionEnd"],
        settingsPath: ".claude/settings.json"
    )

    public static let codex = AgentHookInstaller(
        provider: .codex,
        observedEvents: ["SessionStart", "UserPromptSubmit", "PreToolUse", "PostToolUse",
                         "PermissionRequest", "Stop", "Interrupt", "SessionEnd"],
        settingsPath: ".codex/hooks.json"
    )

    public static let gemini = AgentHookInstaller(
        provider: .gemini,
        observedEvents: ["SessionStart", "BeforeAgent", "BeforeTool", "AfterTool",
                         "Notification", "AfterAgent", "SessionEnd"],
        settingsPath: ".gemini/settings.json"
    )

    public static let antigravity = AgentHookInstaller(
        provider: .antigravity,
        observedEvents: ["SessionStart", "PreInvocation", "PreToolUse", "PostToolUse", "Stop"],
        settingsPath: ".gemini/config/hooks.json"
    )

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

    public var defaultSettingsURL: URL {
        FileManager.default.homeDirectoryForCurrentUser.appending(path: settingsPath)
    }

    public static func backupURL(for settingsURL: URL) -> URL {
        URL(filePath: settingsURL.path(percentEncoded: false) + ".kajo-backup")
    }

    public func command(forExecutablePath executablePath: String) throws -> String {
        guard executablePath.hasPrefix("/"),
              !executablePath.contains("\0"),
              !executablePath.contains("\n"),
              !executablePath.contains("\r")
        else {
            throw Error.invalidExecutablePath
        }
        return "\(shellQuoted(executablePath)) --provider \(provider.rawValue)"
    }

    public func health(
        at settingsURL: URL,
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
        if hasOwnSet {
            guard let set = root[Self.ownSet] else { return .notInstalled }
            guard let command = try? command(forExecutablePath: executablePath) else { return .outdated }
            return set as? NSDictionary == ownSet(command: command) as NSDictionary ? .installed : .outdated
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
                for handler in handlers where isKajoHandler(handler) {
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

    public func install(
        at settingsURL: URL,
        executablePath: String
    ) throws {
        let expectedCommand = try command(forExecutablePath: executablePath)
        let existingData = try readExistingDataIfPresent(at: settingsURL)
        var root = try existingData.map(parseRootObject) ?? [:]

        guard mergeHooks(into: &root, expectedCommand: expectedCommand) else { return }

        if let existingData {
            try existingData.write(to: Self.backupURL(for: settingsURL), options: .atomic)
        }
        try writeRootObject(root, to: settingsURL, existingFileExists: existingData != nil)
    }

    public func uninstall(
        at settingsURL: URL
    ) throws {
        guard let existingData = try readExistingDataIfPresent(at: settingsURL) else { return }
        var root = try parseRootObject(existingData)

        guard removeHooks(from: &root) else { return }

        try existingData.write(to: Self.backupURL(for: settingsURL), options: .atomic)
        try writeRootObject(root, to: settingsURL, existingFileExists: true)
    }
}

// MARK: - Merging and removal

private extension AgentHookInstaller {

    /// Only tool events take a matcher.
    func ownSet(command: String) -> [String: Any] {
        let handler: [String: Any] = ["type": "command", "command": command]
        return Dictionary(uniqueKeysWithValues: observedEvents.map { event in
            (event, event.hasSuffix("ToolUse") ? [["matcher": "", "hooks": [handler]]] : [handler])
        })
    }

    func mergeHooks(into root: inout [String: Any], expectedCommand: String) -> Bool {
        if hasOwnSet {
            let set = ownSet(command: expectedCommand)
            guard root[Self.ownSet] as? NSDictionary != set as NSDictionary else { return false }
            root[Self.ownSet] = set
            return true
        }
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
                    if isKajoHandler(handler) {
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

    func removeHooks(from root: inout [String: Any]) -> Bool {
        if hasOwnSet { return root.removeValue(forKey: Self.ownSet) != nil }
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

    func stripKajoHandlers(from groups: inout [[String: Any]]) -> Bool {
        var changed = false
        var keptGroups: [[String: Any]] = []

        for var group in groups {
            let handlers = (group["hooks"] as? [[String: Any]]) ?? []
            var keptHandlers: [[String: Any]] = []
            var groupHadKajo = false

            for handler in handlers {
                if isKajoHandler(handler) {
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

private extension AgentHookInstaller {

    func isKajoHandler(_ handler: [String: Any]) -> Bool {
        guard (handler["type"] as? String) == "command",
              let command = handler["command"] as? String
        else { return false }
        return isKajoCommand(command)
    }

    func isExactDesiredHandler(_ handler: [String: Any], expectedCommand: String) -> Bool {
        handler.count == 2
            && (handler["type"] as? String) == "command"
            && (handler["command"] as? String) == expectedCommand
    }

    /// Identifies Kajo's hook command without custom JSON keys, which Claude
    /// Code's settings validator rejects. Compound shell pipelines are left alone
    /// so a user script wrapping `kajo-observe` is never overwritten.
    func isKajoCommand(_ command: String) -> Bool {
        let words = shellWords(command)
        guard let executable = words.first,
              URL(filePath: executable).lastPathComponent == "kajo-observe"
        else { return false }

        for index in words.indices.dropFirst().dropLast() {
            if words[index] == "--provider", words[index + 1] == provider.rawValue {
                return true
            }
        }
        return false
    }

    func shellQuoted(_ path: String) -> String {
        let safe = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789/._-+@")
        if path.unicodeScalars.allSatisfy({ safe.contains($0) }) {
            return path
        }
        return "'" + path.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    func shellWords(_ command: String) -> [String] {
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

    func parseRootObject(_ data: Data) throws -> [String: Any] {
        guard !data.isEmpty,
              let json = try? JSONSerialization.jsonObject(with: data),
              let root = json as? [String: Any]
        else {
            throw Error.invalidConfiguration
        }

        if !hasOwnSet, let rawHooks = root["hooks"] {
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

    func readExistingDataIfPresent(at settingsURL: URL) throws -> Data? {
        do {
            return try Data(contentsOf: settingsURL)
        } catch where isNoSuchFile(error) {
            return nil
        }
    }

    func writeRootObject(_ root: [String: Any], to settingsURL: URL, existingFileExists: Bool) throws {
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

    func isNoSuchFile(_ error: any Swift.Error) -> Bool {
        if let cocoa = error as? CocoaError, cocoa.code == .fileReadNoSuchFile {
            return true
        }
        let nsError = error as NSError
        return nsError.domain == NSPOSIXErrorDomain && nsError.code == ENOENT
    }
}
