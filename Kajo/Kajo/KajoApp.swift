//
//  KajoApp.swift
//  Kajo
//

import AppKit
import KajoKit
import SwiftUI

/// Exists only so the island has an owner with a launch moment. `MenuBarExtra`
/// is a scene, and an NSPanel that lives outside the scene graph needs somewhere
/// to be created that is not a view's body.
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let island = IslandController()

    func applicationDidFinishLaunching(_ notification: Notification) {
        island.start()
    }
}

@main
struct KajoApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    // LSUIElement is YES, so there is no Dock icon and no app menu — hence no
    // free Cmd+Q, and the menu below has to provide it. MenuBarExtra is the only
    // scene on purpose: an App with no scenes does not compile, and a WindowGroup
    // would open a stray window at launch. The attention island is an NSPanel
    // owned outside the SwiftUI scene graph and arrives in a later task.
    var body: some Scene {
        MenuBarExtra("Kajo", systemImage: "circle.dotted") {
            ForEach(AgentProvider.allCases, id: \.self) { provider in
                Text(provider.displayName)
            }

            Divider()

            Button("Quit Kajo") {
                NSApplication.shared.terminate(nil)
            }
            .keyboardShortcut("q")
        }
    }
}
