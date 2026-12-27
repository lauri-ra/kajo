import KajoIsland

/// One stop of the introduction. The texts and pictures match Kajo's web page.
enum WelcomePage: Int, CaseIterable {
    case opening, music, agents, notes, controls, ready

    var title: String {
        switch self {
        case .opening: "A dynamic island\nfor your Mac."
        case .music: "Music"
        case .agents: "Coding agents"
        case .notes: "Battery, headphones\nand Focus"
        case .controls: "Volume and\nbrightness"
        case .ready: "That’s Kajo."
        }
    }

    var text: String {
        switch self {
        case .opening: "Kajo is Finnish for a faint glow, like the light that’s left after the sun has set."
        case .music: "Whatever is playing in Apple Music, Spotify, your browser or another app. Point at the island to open it."
        case .agents: "See when an agent needs an approval or an answer, and click to go to its app."
        case .notes: "A short note when something changes, gone again after a moment."
        case .controls: "On the island, in place of the ones macOS shows. Off until you turn them on."
        case .ready: "It hides when nothing is happening. You find it in the menu bar, where you can change all of this later."
        }
    }

    var picture: String {
        switch self {
        case .opening, .ready: "welcome-dusk"
        case .music: "welcome-wave"
        case .agents: "welcome-lights"
        case .notes: "welcome-low"
        case .controls: "welcome-level"
        }
    }

    /// The features that can be switched on and off here.
    var activities: [String] {
        switch self {
        case .opening, .ready: []
        case .music: ["music"]
        case .agents: ["agents"]
        case .notes: ["battery", "headphones", "focus"]
        case .controls: ["volume", "brightness"]
        }
    }

    /// What the island at the top of the window goes through, over and over. Hiding ends it.
    var tour: [WelcomeDemo] {
        switch self {
        case .opening: [.music]
        case .music: [.music, .openMusic]
        case .agents: [.approval, .completion]
        case .notes: [.lowBattery, .headphones, .focus]
        case .controls: [.volume(0.4), .volume(0.5), .volume(0.6), .volume(0.7), .brightness(0.7), .brightness(0.55), .brightness(0.4)]
        case .ready: [.music, .hidden]
        }
    }

    var next: WelcomePage? { WelcomePage(rawValue: rawValue + 1) }
    var previous: WelcomePage? { WelcomePage(rawValue: rawValue - 1) }
}
