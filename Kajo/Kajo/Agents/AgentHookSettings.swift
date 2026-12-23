import AppKit
import KajoAgents
import Observation
import SwiftUI

/// Connects Settings to one agent's hooks and the bundled helper.
///
/// Health is always re-read from the agent's file, never remembered, because the
/// agent and the user edit that file too.
@Observable
final class AgentHooks: Identifiable {
    enum TestState: Equatable {
        case idle, waiting, received
        case failed(String)
    }

    private(set) var health: AgentHookInstaller.Health = .notInstalled
    private(set) var actionError: String?
    private(set) var testState: TestState = .idle

    let installer: AgentHookInstaller
    var id: AgentProvider { installer.provider }
    private var settingsURL: URL { installer.defaultSettingsURL }
    private let helperURL = Bundle.main.bundleURL.appending(path: "Contents/Helpers/kajo-observe")
    private var pendingTest: AgentSessionID?

    init(_ installer: AgentHookInstaller) { self.installer = installer }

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
        health = installer.health(at: settingsURL, executablePath: helperPath)
    }

    /// Repair is the same operation: installing replaces only Kajo's own entries.
    func install() {
        perform { try installer.install(at: settingsURL, executablePath: helperPath) }
    }

    func remove() {
        perform { try installer.uninstall(at: settingsURL) }
    }

    private func perform(_ change: () throws -> Void) {
        do {
            try change()
            actionError = nil
        } catch {
            actionError = "Could not update ~/\(installer.settingsPath): \(error.localizedDescription)"
        }
        refresh()
    }

    /// Runs the bundled helper the way a hook would, so a pass covers the
    /// helper, socket, listener, and ingest rather than just the interface.
    func sendTest() {
        let test = TestObservation(provider: installer.provider)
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
        process.arguments = ["--provider", installer.provider.rawValue]
        process.standardInput = input
        try process.run()
    }
}

struct AgentHookSettingsView: View {
    let agents: [AgentHooks]

    var body: some View {
        SettingsPage {
            Text("Hooks tell Kajo when an agent needs approval or finishes. Kajo only observes and never answers for you.")
                .foregroundStyle(.secondary)
            ForEach(agents) { AgentHookCard(hooks: $0) }
            Text("The test shows an approval on the island for a few seconds. It checks Kajo's side only, so it works before hooks are installed.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .onAppear { refresh() }
        // The files can change while this window sits in the background.
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in refresh() }
    }

    private func refresh() { agents.forEach { $0.refresh() } }
}

private struct AgentHookCard: View {
    let hooks: AgentHooks

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(name).font(.headline)
                Spacer()
                Label(status.title, systemImage: status.symbol).foregroundStyle(status.color)
            }
            Text(status.detail).font(.callout)
            if let next = nextStep { Text(next).font(.callout).foregroundStyle(.orange) }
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
                Button("Test") { hooks.sendTest() }
                    .accessibilityLabel("Send test observation")
                    .disabled(hooks.helperProblem != nil || hooks.testState == .waiting)
                testResult.font(.callout)
            }
            if let problem = hooks.helperProblem ?? hooks.actionError {
                Text(problem).font(.callout).foregroundStyle(.red)
            }
            Text("Adds one Kajo command per event to \(path). Your own settings and hooks are kept, and the previous file is saved next to it, ending in .kajo-backup.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 8))
    }

    private var path: String { "~/" + hooks.installer.settingsPath }

    private var name: String {
        switch hooks.id {
        case .claudeCode: "Claude Code"
        case .codex: "Codex"
        case .gemini: "Gemini CLI"
        case .antigravity: "Antigravity"
        }
    }

    /// Codex skips new and changed hooks until the user approves them there.
    private var nextStep: String? {
        guard hooks.id == .codex, hooks.health == .installed else { return nil }
        return "Codex ignores new hooks until you trust them: type /hooks in Codex and approve Kajo's."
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
            ("Hooks installed", "\(name) reports to this copy of Kajo.", "checkmark.circle.fill", .green)
        case .notInstalled:
            ("Not installed", "Kajo cannot see \(name) sessions yet.", "circle.dashed", .secondary)
        case .outdated:
            ("Needs repair", "Some hooks are missing or changed, or point to another copy of Kajo.",
             "exclamationmark.triangle.fill", .orange)
        case .invalidConfiguration:
            ("File unreadable", "Kajo will not touch \(path) until it is valid. Fix the file, then return here.",
             "xmark.octagon.fill", .red)
        }
    }
}
