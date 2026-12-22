import AppKit
import KajoAgents
import Observation
import SwiftUI

/// Connects Settings to the hook installer and the bundled helper.
///
/// Health is always re-read from the settings file, never remembered, because
/// Claude Code and the user edit that file too.
@Observable
final class ClaudeCodeHooks {
    enum TestState: Equatable {
        case idle, waiting, received
        case failed(String)
    }

    private(set) var health: ClaudeCodeHookInstaller.Health = .notInstalled
    private(set) var actionError: String?
    private(set) var testState: TestState = .idle

    private let settingsURL = ClaudeCodeHookInstaller.defaultSettingsURL
    private let helperURL = Bundle.main.bundleURL.appending(path: "Contents/Helpers/kajo-observe")
    private var pendingTest: AgentSessionID?

    private static let testTimeout: Duration = .seconds(3)
    private static let testVisibility: Duration = .seconds(8)

    private var helperPath: String { helperURL.path(percentEncoded: false) }

    /// Why the helper cannot be installed from here, if it cannot.
    var helperProblem: String? {
        // macOS runs a freshly downloaded app from a temporary random path, and
        // hooks pointing there would break at the next launch.
        if helperPath.contains("/AppTranslocation/") {
            return "Move Kajo to the Applications folder and reopen it before installing hooks."
        }
        if !FileManager.default.isExecutableFile(atPath: helperPath) {
            return "The kajo-observe helper is missing from this copy of Kajo."
        }
        return nil
    }

    func refresh() {
        health = ClaudeCodeHookInstaller.health(at: settingsURL, executablePath: helperPath)
    }

    /// Repair is the same operation: installing replaces only Kajo's own entries.
    func install() {
        perform { try ClaudeCodeHookInstaller.install(at: settingsURL, executablePath: helperPath) }
    }

    func remove() {
        perform { try ClaudeCodeHookInstaller.uninstall(at: settingsURL) }
    }

    private func perform(_ change: () throws -> Void) {
        do {
            try change()
            actionError = nil
        } catch {
            actionError = "Could not update Claude Code settings: \(error.localizedDescription)"
        }
        refresh()
    }

    /// Runs the bundled helper the way a hook would, so a pass covers the
    /// helper, socket, listener, and ingest rather than just the interface.
    func sendTest() {
        let test = ClaudeCodeTestObservation()
        pendingTest = test.sessionID
        testState = .waiting
        do {
            try runHelper(with: test.requestPayload())
        } catch {
            pendingTest = nil
            testState = .failed("The helper could not run: \(error.localizedDescription)")
            return
        }
        Task {
            try? await Task.sleep(for: Self.testTimeout)
            if pendingTest == test.sessionID {
                pendingTest = nil
                testState = .failed("Nothing arrived. Quit any other copy of Kajo, reopen this one, and try again.")
            }
            try? await Task.sleep(for: Self.testVisibility - Self.testTimeout)
            try? runHelper(with: test.endPayload())
        }
    }

    func didIngest(_ event: AgentEvent) {
        guard event.sessionID == pendingTest, event.kind == .attentionRequested else { return }
        pendingTest = nil
        testState = .received
    }

    private func runHelper(with payload: Data) throws {
        let input = Pipe()
        // The pipe buffers this small payload, so it can be written and closed
        // before launch without waiting for the helper to read it.
        try input.fileHandleForWriting.write(contentsOf: payload)
        try input.fileHandleForWriting.close()
        let process = Process()
        process.executableURL = helperURL
        process.arguments = ["--provider", AgentProvider.claudeCode.rawValue]
        process.standardInput = input
        try process.run()
    }
}

struct ClaudeCodeSettingsView: View {
    let hooks: ClaudeCodeHooks

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Claude Code").font(.title2.bold())
            Text("Hooks tell Kajo when Claude Code needs approval or finishes. Kajo only observes and never answers for you.")
                .foregroundStyle(.secondary)

            VStack(alignment: .leading, spacing: 8) {
                Label(status.title, systemImage: status.symbol)
                    .font(.headline)
                    .foregroundStyle(status.color)
                Text(status.detail).font(.callout)
                HStack {
                    if hooks.health == .notInstalled {
                        Button("Install hooks") { hooks.install() }.disabled(hooks.helperProblem != nil)
                    }
                    if hooks.health == .outdated {
                        Button("Repair hooks") { hooks.install() }.disabled(hooks.helperProblem != nil)
                    }
                    if hooks.health == .installed || hooks.health == .outdated {
                        Button("Remove hooks") { hooks.remove() }
                    }
                }
                if let problem = hooks.helperProblem ?? hooks.actionError {
                    Text(problem).font(.callout).foregroundStyle(.red)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 8))

            Text("Changes ~/.claude/settings.json, adding one Kajo command to each of: "
                 + ClaudeCodeHookInstaller.observedEvents.joined(separator: ", ")
                 + ". Your other settings and hooks are kept, and the previous file is saved as settings.json.kajo-backup.")
                .font(.caption).foregroundStyle(.secondary)

            Divider()

            HStack {
                Button("Send test observation") { hooks.sendTest() }
                    .disabled(hooks.helperProblem != nil || hooks.testState == .waiting)
                testResult.font(.callout)
            }
            Text("Shows a test approval in the queue for a few seconds. It checks Kajo's side only, so it works before hooks are installed.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(24)
        .frame(width: 570)
        .onAppear { hooks.refresh() }
        // The file can change while this window sits in the background.
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
            hooks.refresh()
        }
    }

    @ViewBuilder private var testResult: some View {
        switch hooks.testState {
        case .idle: EmptyView()
        case .waiting: ProgressView().controlSize(.small)
        case .received: Text("Received").foregroundStyle(.green)
        case .failed(let reason): Text(reason).foregroundStyle(.red)
        }
    }

    private var status: (title: String, detail: String, symbol: String, color: Color) {
        switch hooks.health {
        case .installed:
            ("Hooks installed", "Claude Code reports to this copy of Kajo.", "checkmark.circle.fill", .green)
        case .notInstalled:
            ("Hooks not installed", "Kajo cannot see Claude Code sessions yet.", "circle.dashed", .secondary)
        case .outdated:
            ("Hooks need repair", "Some hooks are missing or changed, or point to another copy of Kajo.",
             "exclamationmark.triangle.fill", .orange)
        case .invalidConfiguration:
            ("Settings file unreadable", "Kajo will not touch ~/.claude/settings.json until it is valid. Fix the file, then return here.",
             "xmark.octagon.fill", .red)
        }
    }
}
