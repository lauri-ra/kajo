import AppKit
import KajoAgents
import SwiftUI

/// Takes the user to where a session runs.
enum SessionOpener {

    /// Opens the exact chat in the Claude app. Other apps offer no link to one
    /// terminal, so those only come to the front. Returns false if it cannot.
    static func open(_ locator: SessionLocator) -> Bool {
        let workspace = NSWorkspace.shared
        if let chat = locator.claudeChatURL,
           let app = workspace.urlForApplication(withBundleIdentifier: SessionLocator.claudeAppBundleID) {
            workspace.open([chat], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
            return true
        }
        // The identifier comes from outside, so it may only pick a running app,
        // never start one. Reopening it is what brings it forward: macOS ignores
        // a plain request to activate from an app that is not active itself.
        guard let id = locator.applicationBundleID,
              let app = NSRunningApplication.runningApplications(withBundleIdentifier: id).first?.bundleURL
        else { return false }
        workspace.openApplication(at: app, configuration: NSWorkspace.OpenConfiguration())
        return true
    }
}

/// Dims while pressed, since nothing else on the island marks these as buttons.
struct AgentButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.6 : 1)
    }
}
