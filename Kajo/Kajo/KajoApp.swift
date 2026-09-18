//
//  KajoApp.swift
//  Kajo
//

import AppKit
import KajoKit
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
    private(set) lazy var simulator = EventSimulator(store: store)
    private lazy var island = IslandController(store: store)
    private var observationListener: ObservationListener?

    func applicationDidFinishLaunching(_ notification: Notification) {
        store.start()
        island.start()
        let logger = Logger(subsystem: "com.lauri-ra.Kajo", category: "Observation")
        let listener = ObservationListener { envelope in
            // The next M2 slice will map envelopes into AgentEvents. Until
            // then, exercise receipt without exposing or retaining payloads.
            logger.debug("Received observation from \(envelope.provider.rawValue, privacy: .public)")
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
}

@main
struct KajoApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    // LSUIElement is YES, so there is no Dock icon and no app menu — hence no
    // free Cmd+Q, and the menu below has to provide it. MenuBarExtra is the only
    // scene on purpose: an App with no scenes does not compile, and a WindowGroup
    // would open a stray window at launch. The island itself is an NSPanel owned
    // by the delegate.
    var body: some Scene {
        MenuBarExtra("Kajo", systemImage: "circle.dotted") {
            SimulatorMenu(store: delegate.store, simulator: delegate.simulator)

            Divider()

            Button("Quit Kajo") {
                NSApplication.shared.terminate(nil)
            }
            .keyboardShortcut("q")
        }
    }
}
