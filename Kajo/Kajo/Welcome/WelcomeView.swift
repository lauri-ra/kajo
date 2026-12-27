import KajoAgents
import KajoIsland
import SwiftUI

/// A short tour in the look of Kajo's web page. Every feature is switched on or
/// off on the page that shows it.
struct WelcomeView: View {
    let preferences: ActivityPreferences
    let agents: [AgentHooks]
    let loginItem: LoginItem
    let hasNotch: Bool

    /// Closing the window does the same, so this only names it.
    let isFirstTime: Bool
    let done: () -> Void

    @State private var page = WelcomePage.opening
    @State private var hasRisen = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let size = CGSize(width: 900, height: 580)

    var body: some View {
        ZStack {
            WelcomePicture(name: page.picture).id(page.picture).transition(.opacity)
            grain
            LinearGradient(stops: [.init(color: .clear, location: 0.35), .init(color: .black.opacity(0.62), location: 1)],
                           startPoint: .top, endPoint: .bottom)
            // The window opens at night, and then the glow appears.
            Color.black.opacity(hasRisen ? 0 : 1).allowsHitTesting(false)
            words.opacity(hasRisen ? 1 : 0)
            WelcomeIsland(tour: page.tour, hasNotch: hasNotch)
                .frame(maxHeight: .infinity, alignment: .top)
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
        .clipped()
        .onAppear {
            refreshAgents()
            withAnimation(reduceMotion ? nil : .easeOut(duration: 1.8)) { hasRisen = true }
        }
        // The agents' files can change while this window sits in the background.
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in refreshAgents() }
    }

    /// Film grain, over the picture but under everything else.
    @ViewBuilder private var grain: some View {
        if let image = WelcomePicture.load("welcome-grain") {
            Rectangle().fill(ImagePaint(image: Image(nsImage: image), scale: 0.7))
                .blendMode(.overlay).opacity(0.35)
                .allowsHitTesting(false)
        }
    }

    private var words: some View {
        HStack(alignment: .bottom, spacing: 40) {
            VStack(alignment: .leading, spacing: 14) {
                Text(page.title)
                    .font(.custom("Helvetica Neue", size: page == .opening ? 52 : 42)).tracking(-1.3)
                    .accessibilityAddTraits(.isHeader)
                Text(page.text)
                    .font(.custom("Helvetica Neue", size: 15)).lineSpacing(3)
                    .foregroundStyle(.white.opacity(0.8))
                    .frame(maxWidth: 380, alignment: .leading)
            }
            .fixedSize(horizontal: false, vertical: true)
            .id(page)
            .transition(change)

            Spacer(minLength: 0)

            VStack(alignment: .trailing, spacing: 18) {
                choices.id(page).transition(change)
                navigation
            }
            .frame(width: 330, alignment: .trailing)
        }
        .padding(.horizontal, 36)
        .padding(.bottom, 34)
        .frame(maxHeight: .infinity, alignment: .bottom)
    }

    private var change: AnyTransition { reduceMotion ? .opacity : AnyTransition(BlurFade(radius: 10)) }

    @ViewBuilder private var choices: some View {
        let shown = page.activities.compactMap { id in preferences.ordered.first { $0.id.rawValue == id } }
        if !shown.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(shown, id: \.id) { WelcomeSwitch(activity: $0, preferences: preferences) }
                if page == .agents, let id = shown.first?.id, preferences.settings.isEnabled(id) {
                    AgentConnections(agents: agents)
                }
            }
            .modifier(WelcomePanel())
        } else if page == .ready {
            VStack(alignment: .leading, spacing: 8) { LoginItemToggle(loginItem: loginItem) }
                .frame(maxWidth: .infinity, alignment: .leading)
                .modifier(WelcomePanel())
        }
    }

    private var navigation: some View {
        HStack(spacing: 18) {
            if let previous = page.previous {
                Button("Back") { go(to: previous) }
                    .buttonStyle(.plain).foregroundStyle(.white.opacity(0.75))
                    .font(.custom("Helvetica Neue", size: 14))
            }
            Button(page.next == nil ? (isFirstTime ? "Get Started" : "Done") : "Continue") {
                if let next = page.next { go(to: next) } else { done() }
            }
            .buttonStyle(GlassButtonStyle())
            .keyboardShortcut(.defaultAction)
        }
    }

    private func go(to next: WelcomePage) {
        withAnimation(.smooth(duration: reduceMotion ? 0.2 : 0.7)) { page = next }
    }

    private func refreshAgents() { agents.forEach { $0.refresh() } }
}

/// One of the web page's pictures, coming slowly to rest.
private struct WelcomePicture: View {
    let name: String

    @State private var hasSettled = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if let image = Self.load(name) {
            Image(nsImage: image).resizable().scaledToFill()
                .frame(width: WelcomeView.size.width, height: WelcomeView.size.height)
                .scaleEffect(hasSettled || reduceMotion ? 1 : 1.08)
                .clipped()
                .onAppear { withAnimation(.easeOut(duration: 3)) { hasSettled = true } }
                .accessibilityHidden(true)
        }
    }

    static func load(_ name: String) -> NSImage? {
        Bundle.main.url(forResource: name, withExtension: "webp").flatMap(NSImage.init(contentsOf:))
    }
}

private struct WelcomeSwitch: View {
    let activity: any IslandActivity
    let preferences: ActivityPreferences

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: activity.symbolName).font(.system(size: 14)).frame(width: 24)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(activity.title).font(.system(size: 13, weight: .medium))
                if let permission = activity.permission {
                    Text(permission).font(.system(size: 11)).foregroundStyle(.white.opacity(0.65))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 4)
            MissingPermissionButton(activity: activity, preferences: preferences).font(.system(size: 11))
            Toggle(activity.title, isOn: preferences.isEnabled(activity))
                .labelsHidden().toggleStyle(.switch).controlSize(.small)
        }
    }
}

/// Connecting an agent adds Kajo's hooks to its settings. Everything else about
/// hooks, such as removing them, is in Settings.
private struct AgentConnections: View {
    let agents: [AgentHooks]

    var body: some View {
        Divider()
        Text("Connect the ones you use").font(.system(size: 11)).foregroundStyle(.white.opacity(0.65))
        Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 8) {
            ForEach(0..<(agents.count + 1) / 2, id: \.self) { row in
                GridRow { ForEach(agents.dropFirst(row * 2).prefix(2)) { button($0) } }
            }
        }
        // The same for every agent, since they share the helper.
        if let problem = agents.first?.helperProblem {
            note(problem)
        } else {
            ForEach(agents) { hooks in
                if let error = hooks.actionError {
                    note(error)
                } else if hooks.health == .invalidConfiguration {
                    note("\(hooks.name)’s settings file has a mistake in it. See Settings > Agents.")
                } else if let next = hooks.nextStep {
                    note(next)
                }
            }
        }
    }

    private func button(_ hooks: AgentHooks) -> some View {
        let isConnected = hooks.health == .installed
        return Button { hooks.install() } label: {
            Label(hooks.name, systemImage: isConnected ? "checkmark" : "plus")
                .font(.system(size: 12, weight: .medium))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(.white.opacity(isConnected ? 0.22 : 0.1), in: .rect(cornerRadius: 8))
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(isConnected || hooks.helperProblem != nil || hooks.health == .invalidConfiguration)
        .accessibilityLabel(isConnected ? "\(hooks.name) connected" : "Connect \(hooks.name)")
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.system(size: 11)).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
    }
}

/// Dark glass, so that controls can be read over the brightest part of a picture.
private struct WelcomePanel: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(16)
            .background(Color(red: 0.04, green: 0.06, blue: 0.13).opacity(0.72), in: .rect(cornerRadius: 16, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(.white.opacity(0.12)) }
    }
}

private struct GlassButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        let label = configuration.label
            .font(.custom("Helvetica Neue", size: 15))
            .padding(.horizontal, 26).padding(.vertical, 12)
            .contentShape(.capsule)
            .opacity(configuration.isPressed ? 0.7 : 1)
        if #available(macOS 26, *) {
            label.glassEffect(.regular.tint(Color(red: 0.04, green: 0.07, blue: 0.15).opacity(0.45)).interactive(), in: .capsule)
        } else {
            label.background(.ultraThinMaterial, in: .capsule)
                .overlay { Capsule().strokeBorder(.white.opacity(0.25)) }
        }
    }
}
