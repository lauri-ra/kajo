//
//  KajoApp.swift
//  Kajo
//

import AppKit
import KajoAgents
import KajoBattery
import KajoIPC
import KajoIsland
import OSLog
import SwiftUI

/// Holds the objects that outlive any view, and gives them a launch moment.
///
/// `MenuBarExtra` is a scene, and neither an NSPanel that lives outside the
/// SwiftUI scene graph nor a repeating timer can be created in a view's body
/// without being created again on every redraw.
final class AppDelegate: NSObject, NSApplicationDelegate {

    /// For trying things by hand, so only debug builds show it unasked. In others, before opening Kajo:
    /// `defaults write com.lauri-ra.Kajo showsSimulator -bool true`
    let showsSimulator = UserDefaults.standard.object(forKey: "showsSimulator") as? Bool ?? AppDelegate.isDebugBuild
    #if DEBUG
    private static let isDebugBuild = true
    #else
    private static let isDebugBuild = false
    #endif

    let store = AttentionStore()
    let settings = NotificationSettings()
    let agentHooks = [AgentHooks(.claudeCode), AgentHooks(.codex), AgentHooks(.gemini), AgentHooks(.antigravity)]
    let displays = DisplaySelection()
    let loginItem = LoginItem()
    let welcome = WelcomeWindow()
    private(set) lazy var simulator = EventSimulator(store: store)
    private(set) lazy var agents = AgentActivity(store: store, settings: settings)
    let music = MusicActivity()
    let battery = BatteryActivity()
    let headphones = HeadphoneActivity()
    let focus = FocusActivity()
    let volume = LevelActivity.volume()
    let brightness = LevelActivity.brightness()
    let demo = DemoActivity()
    private lazy var activities: [any IslandActivity] = [agents, music, battery, headphones, focus, volume, brightness]
        + (showsSimulator ? [demo] : [])
    private(set) lazy var activityPreferences = ActivityPreferences(activities: activities)
    private(set) lazy var island = IslandController(displays: displays, activities: activities,
                                                    preferences: activityPreferences)
    private var observationListener: ObservationListener?
    private var agentIngest = AgentIngest()
    private lazy var agentProcesses = AgentProcessWatcher { [weak self] id in
        guard let self else { return }
        antigravitySteps.forget(id)
        store.apply(agentIngest.sessionVanished(id, at: .now))
    }
    private lazy var antigravitySteps = AntigravityStepWatcher { [weak self] message, isWaiting in
        guard let self else { return }
        store.apply(agentIngest.approval(for: message, isWaiting: isWaiting, at: .now))
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        store.start()
        agents.start(on: island)
        music.start(on: island)
        battery.start(on: island)
        headphones.start(on: island)
        focus.start(on: island)
        volume.start(on: island)
        brightness.start(on: island)
        demo.start(on: island)
        welcome.finishFirst(then: { [island] in island.start() }, content: welcomeView)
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

    func showWelcome() { welcome.show(content: welcomeView) }

    private func welcomeView() -> some View {
        WelcomeView(preferences: activityPreferences, agents: agentHooks, loginItem: loginItem,
                    hasNotch: displays.metrics?.hasNotch == true, isFirstTime: welcome.isPending) { [welcome] in welcome.close() }
    }

    func applicationWillTerminate(_ notification: Notification) {
        observationListener?.stop()
    }

    private func ingest(_ envelope: ObservationEnvelope, receivedAt: Date) {
        let events = agentIngest.events(from: envelope, receivedAt: receivedAt)
        store.apply(events)
        for event in events {
            agentHooks.forEach { $0.didIngest(event) }
            agentProcesses.follow(event)
        }
        antigravitySteps.follow(envelope)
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
            if delegate.store.blockedCount > 0 {
                Text("\(delegate.store.blockedCount) waiting for you")
            }
            Button("Show Agents") { delegate.island.expand(delegate.agents.id) }
                .disabled(delegate.welcome.isPending || !delegate.activityPreferences.settings.isEnabled(delegate.agents.id))

            Divider()

            if delegate.displays.available.count > 1 {
                Picker("Display", selection: Binding(get: { delegate.displays.selectedID }, set: { delegate.displays.select($0) })) {
                    Text("Main Display").tag(UInt32?.none)
                    Divider()
                    ForEach(delegate.displays.available) { Text($0.name).tag(UInt32?.some($0.id)) }
                }
            }
            SettingsLink { Text("Settings…") }
                .keyboardShortcut(",")
            Button("Welcome to Kajo…") { delegate.showWelcome() }

            if delegate.showsSimulator {
                Menu("Simulator") {
                    Toggle("Show ongoing demo activity",
                           isOn: Binding { delegate.demo.isRunning } set: { delegate.demo.setRunning($0) })
                    Menu("Battery") {
                        Button("Plug in") { delegate.battery.simulate(.pluggedIn) }
                        Button("Unplug") { delegate.battery.simulate(.unplugged) }
                        Button("Run low") { delegate.battery.simulate(.low) }
                    }
                    Menu("Headphones") {
                        Button("Connect") { delegate.headphones.simulate(isLow: false) }
                        Button("Run low") { delegate.headphones.simulate(isLow: true) }
                    }
                    Divider()
                    SimulatorMenu(store: delegate.store, simulator: delegate.simulator)
                }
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
                GeneralSettingsView(loginItem: delegate.loginItem)
                    .tabItem { Label("General", systemImage: "gearshape") }
                ActivitySettingsView(preferences: delegate.activityPreferences)
                    .tabItem { Label("Activities", systemImage: "square.stack") }
                NotificationSettingsView(settings: delegate.settings)
                    .tabItem { Label("Notifications", systemImage: "bell") }
                AgentHookSettingsView(agents: delegate.agentHooks)
                    .tabItem { Label("Agents", systemImage: "terminal") }
            }
        }
    }
}
