//
//  KajoApp.swift
//  Kajo
//

import AppKit
import KajoAgents
import KajoIPC
import OSLog
import SwiftUI

/// Holds the objects that outlive any view, and gives them a launch moment.
///
/// `MenuBarExtra` is a scene, and neither an NSPanel that lives outside the
/// SwiftUI scene graph nor a repeating timer can be created in a view's body
/// without being created again on every redraw.
final class AppDelegate: NSObject, NSApplicationDelegate {

    let store = AttentionStore()
    let settings = NotificationSettings()
    let claudeCodeHooks = ClaudeCodeHooks()
    private(set) lazy var simulator = EventSimulator(store: store)
    private(set) lazy var island = IslandController(store: store, settings: settings)
    private var observationListener: ObservationListener?
    private var claudeCodeIngest = ClaudeCodeIngest()

    func applicationDidFinishLaunching(_ notification: Notification) {
        store.start()
        island.start()
        let logger = Logger(subsystem: "com.lauri-ra.Kajo", category: "Observation")
        let listener = ObservationListener { [weak self] envelope in
            // Stamped on arrival, since no payload carries a time of its own.
            // The main queue keeps arrival order, which approval matching needs.
            let receivedAt = Date.now
            DispatchQueue.main.async {
                self?.ingest(envelope, receivedAt: receivedAt)
            }
        }
        do {
            try listener.start()
            observationListener = listener
        } catch {
            logger.error("Observation listener could not start")
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        observationListener?.stop()
    }

    /// Codex envelopes produce no events until its ingest exists.
    private func ingest(_ envelope: ObservationEnvelope, receivedAt: Date) {
        let events = claudeCodeIngest.events(from: envelope, receivedAt: receivedAt)
        store.apply(events)
        for event in events { claudeCodeHooks.didIngest(event) }
    }
}

@main
struct KajoApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    // LSUIElement is YES, so there is no Dock icon and no app menu — hence no
    // free Cmd+Q, and the menu below has to provide it. Settings opens only on
    // demand; the island itself is an NSPanel owned by the delegate.
    var body: some Scene {
        MenuBarExtra {
            Button("Show queue") { delegate.island.showQueue() }
                .accessibilityLabel("Show Kajo attention queue")
            Text(delegate.store.blockedCount == 0
                 ? "Nothing blocked"
                 : "\(delegate.store.blockedCount) waiting for attention")

            Menu("Display") {
                Button(delegate.island.selectedDisplayID == nil ? "✓ System main display" : "System main display") {
                    delegate.island.selectDisplay(nil)
                }
                ForEach(delegate.island.displays) { display in
                    Button((delegate.island.selectedDisplayID == display.id ? "✓ " : "") + display.name) {
                        delegate.island.selectDisplay(display.id)
                    }
                }
            }
            SettingsLink { Text("Settings…") }

            Menu("Simulator") {
                SimulatorMenu(store: delegate.store, simulator: delegate.simulator)
            }

            Divider()

            Button("Quit Kajo") {
                NSApplication.shared.terminate(nil)
            }
            .keyboardShortcut("q")
        } label: {
            Image(systemName: delegate.store.blockedCount > 0 ? "circle.inset.filled" : "circle.dotted")
                .accessibilityLabel(delegate.store.blockedCount > 0
                    ? "Kajo, \(delegate.store.blockedCount) items waiting" : "Kajo")
        }
        Settings {
            TabView {
                NotificationSettingsView(settings: delegate.settings)
                    .tabItem { Label("Notifications", systemImage: "bell") }
                ClaudeCodeSettingsView(hooks: delegate.claudeCodeHooks)
                    .tabItem { Label("Claude Code", systemImage: "terminal") }
            }
        }
    }
}
