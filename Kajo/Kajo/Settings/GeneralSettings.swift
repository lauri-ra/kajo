import AppKit
import Observation
import ServiceManagement
import SwiftUI

/// Whether macOS opens Kajo at login. macOS keeps the answer and the user can
/// change it in System Settings too, so it is always re-read, never saved here.
@Observable
final class LoginItem {
    private(set) var status = SMAppService.mainApp.status
    private(set) var error: String?

    /// Turned off in System Settings. Only the user can turn it back on, there.
    var isBlocked: Bool { status == .requiresApproval }

    func refresh() { status = SMAppService.mainApp.status }

    func setEnabled(_ enabled: Bool) {
        error = nil
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            self.error = error.localizedDescription
        }
        refresh()
        if isBlocked {
            // The explanation shown for this says more than the error does.
            error = nil
            if enabled { SMAppService.openSystemSettingsLoginItems() }
        }
    }
}

struct GeneralSettingsView: View {
    let loginItem: LoginItem

    var body: some View {
        SettingsPage { LoginItemToggle(loginItem: loginItem) }
    }
}

struct LoginItemToggle: View {
    let loginItem: LoginItem

    var body: some View {
        Group {
            Toggle("Open Kajo at login", isOn: Binding(get: {
                loginItem.status == .enabled
            }, set: { loginItem.setEnabled($0) }))
            if loginItem.isBlocked {
                HStack {
                    Text("Kajo is turned off in System Settings > General > Login Items.")
                        .foregroundStyle(.orange)
                    Button("Open Login Items…") { SMAppService.openSystemSettingsLoginItems() }
                }
                .font(.callout)
            } else if let error = loginItem.error {
                Text("Could not change this: \(error)").font(.callout).foregroundStyle(.red)
            }
        }
        .onAppear { loginItem.refresh() }
        // It can change in System Settings while this window sits in the background.
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
            loginItem.refresh()
        }
    }
}
