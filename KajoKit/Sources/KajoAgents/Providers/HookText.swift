import Foundation

/// Turns what a tool was asked to do into one short line for the island.
enum HookText {
    /// Provider text is shown, never run. This only keeps it to one short line.
    static func displayLine(_ text: String?, limit: Int) -> String? {
        guard let text else { return nil }
        let line = text.split(whereSeparator: \.isNewline)
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespaces)
        guard !line.isEmpty else { return nil }
        return line.count > limit ? String(line.prefix(limit - 1)) + "…" : line
    }

    /// What an approval is for, in the form a person would check before allowing it.
    static func requestDetail(_ input: JSONValue?) -> String? {
        input?["command"]?.stringValue
            ?? input?["file_path"]?.stringValue
            ?? input?["url"]?.stringValue
            ?? input?["pattern"]?.stringValue
    }

    /// A glanceable label such as "Read .gitignore": a file name rather than its
    /// path, and a command's description when the agent wrote one.
    static func activityLabel(tool: String?, input: JSONValue?) -> String {
        let fileName = input?["file_path"]?.stringValue.map { URL(fileURLWithPath: $0).lastPathComponent }
        let detail = input?["description"]?.stringValue ?? fileName ?? requestDetail(input)
        let label = [tool ?? "Tool", detail].compactMap { $0 }.joined(separator: " ")
        return displayLine(label, limit: 80) ?? "Tool"
    }
}
