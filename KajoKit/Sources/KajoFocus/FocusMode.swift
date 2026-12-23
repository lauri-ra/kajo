import Foundation

/// One of the user's Focus modes, such as Do Not Disturb or Work.
public struct FocusMode: Equatable, Sendable {
    public let name: String
    public let symbolName: String

    /// The name of a system colour, such as `systemIndigoColor`.
    public let colorName: String

    public init(name: String, symbolName: String, colorName: String) {
        self.name = name
        self.symbolName = symbolName
        self.colorName = colorName
    }

    /// For when macOS does not say which one it is.
    public static let unknown = FocusMode(name: "Focus", symbolName: "moon.fill", colorName: "systemIndigoColor")
}

/// A change of Focus, read from the system log. macOS announces that Focus was
/// turned on or off but not which one, and only the log says that to other apps.
public struct FocusChange: Equatable, Sendable {
    /// Nil once no Focus is on.
    public let current: FocusMode?
    public let previous: FocusMode?

    /// What the log line begins with. Its format is not documented and can change
    /// in any update, so anything unexpected has to end in nil.
    public static let logMessage = "Did receive state update"

    public init?(logMessage: String) {
        guard logMessage.hasPrefix(Self.logMessage) else { return nil }
        // The log cuts long lines short, so the end may be missing.
        let states = logMessage.components(separatedBy: "previousState:")
        current = Self.mode(in: states[0])
        previous = states.count > 1 ? Self.mode(in: states[1]) : nil
    }

    /// Finds the last change in the output of the `log` tool, one JSON object per line.
    public static func last(in output: Data) -> FocusChange? {
        output.split(separator: UInt8(ascii: "\n")).reversed().lazy
            .compactMap { try? JSONDecoder().decode(Line.self, from: Data($0)) }
            .compactMap { FocusChange(logMessage: $0.eventMessage) }.first
    }

    private struct Line: Decodable { let eventMessage: String }

    private static func mode(in state: String) -> FocusMode? {
        guard let start = state.range(of: "<DNDMode:") else { return nil }
        let text = state[start.upperBound...]
        func value(_ key: String, endingAt next: String) -> String? {
            guard let start = text.range(of: "; \(key): "),
                  let end = text.range(of: "; \(next): ", range: start.upperBound..<text.endIndex) else { return nil }
            let value = String(text[start.upperBound..<end.lowerBound])
            return value.isEmpty || value == "(null)" ? nil : value
        }
        // Users name their own, so look for what follows the name, not for a semicolon.
        guard let name = value("name", endingAt: "modeIdentifier") else { return nil }
        return FocusMode(name: name,
                         symbolName: value("symbolImageName", endingAt: "tintColorName") ?? FocusMode.unknown.symbolName,
                         colorName: value("tintColorName", endingAt: "symbolDescriptor") ?? FocusMode.unknown.colorName)
    }
}
