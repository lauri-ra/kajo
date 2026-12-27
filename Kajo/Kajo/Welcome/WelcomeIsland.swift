import KajoAgents
import KajoBattery
import KajoFocus
import KajoIsland
import KajoMusic
import SwiftUI

/// Something the island in the introduction can show. All names are made up.
enum WelcomeDemo: Hashable {
    case hidden, music, openMusic, approval, completion, lowBattery, headphones, focus
    case volume(Double), brightness(Double)

    var duration: Duration {
        switch self {
        case .volume(let level): .seconds(level == 0.7 ? 1.8 : 0.35)
        case .brightness(let level): .seconds(level == 0.4 ? 1.8 : 0.35)
        case .openMusic: .seconds(6)
        default: .seconds(2.8)
        }
    }
}

/// The real island's views with pretend content, inside the introduction's
/// window. It has a notch if the Mac's own island does.
struct WelcomeIsland: View {
    let tour: [WelcomeDemo]
    let hasNotch: Bool

    @State private var demo = WelcomeDemo.hidden

    /// Kept while hidden or open, so there is something to fade out.
    @State private var lastCompact = WelcomeDemo.music
    @State private var isPlaying = true
    @State private var playhead = Playhead(position: 84, date: .now, isMoving: true, duration: 221)
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Taller than it needs, since the layout keeps open content well clear of the bottom of a screen.
    static let height: CGFloat = 300
    private static let width: CGFloat = 480
    private static let housing = CGSize(width: 185, height: 32)

    var body: some View {
        IslandView(
            layout: IslandLayout(on: metrics, phase: phase, elapsed: 0, motion: reduceMotion ? .reduced : .standard,
                                 compact: compactLayout, expandedSize: CGSize(width: MusicMetrics.width, height: MusicMetrics.height),
                                 showsSwitcher: false, maxExpandedWidth: MusicMetrics.width),
            isExpanded: phase == .expanded, reduceMotion: reduceMotion, isCompactShown: phase == .compact,
            compact: IslandSlot(activity: compactID, revision: revision, view: AnyView(compactView)),
            compactFrame: IslandLayout.compactFrame(of: compactLayout, on: metrics),
            expanded: IslandSlot(activity: ActivityID(rawValue: "music"), revision: revision, width: MusicMetrics.width,
                                 view: AnyView(openMusic))
        )
        .frame(width: Self.width, height: Self.height)
        .background(alignment: .top) {
            // A real notch stays when the island hides.
            if hasNotch {
                UnevenRoundedRectangle(bottomLeadingRadius: 10, bottomTrailingRadius: 10)
                    .fill(.black).frame(width: Self.housing.width, height: Self.housing.height)
            }
        }
        .task(id: tour) { await play() }
    }

    private func play() async {
        // The first page brings the island in; later ones change what it shows.
        if demo == .hidden { try? await Task.sleep(for: .seconds(0.8)) }
        repeat {
            for next in tour {
                // The movement is the point of a tour, so without it one picture is enough.
                if reduceMotion, next == .hidden { continue }
                guard !Task.isCancelled else { return }
                demo = next
                if next != .hidden, next != .openMusic { lastCompact = next }
                // Coming back again and again would look like a glitch.
                if reduceMotion || next == .hidden { return }
                try? await Task.sleep(for: next.duration)
            }
        } while !Task.isCancelled
    }

    private var phase: IslandPresentation.Phase {
        switch demo {
        case .hidden: .absent
        case .openMusic: .expanded
        default: .compact
        }
    }

    private var metrics: ScreenMetrics {
        let frame = CGRect(x: 0, y: 0, width: Self.width, height: Self.height)
        guard hasNotch else { return ScreenMetrics(frame: frame) }
        let housing = Self.housing, side = (Self.width - housing.width) / 2
        return ScreenMetrics(
            frame: frame,
            auxiliaryTopLeftArea: CGRect(x: 0, y: Self.height - housing.height, width: side, height: housing.height),
            auxiliaryTopRightArea: CGRect(x: side + housing.width, y: Self.height - housing.height, width: side, height: housing.height),
            safeAreaTop: housing.height)
    }

    private var revision: Int {
        var hasher = Hasher()
        hasher.combine(demo)
        hasher.combine(isPlaying)
        hasher.combine(playhead.position)
        return hasher.finalize()
    }

    /// The same for each step of one level, so its bar moves instead of fading.
    private var compactID: ActivityID {
        switch lastCompact {
        case .volume: ActivityID(rawValue: "volume")
        case .brightness: ActivityID(rawValue: "brightness")
        default: ActivityID(rawValue: "\(lastCompact)")
        }
    }

    private var compactLayout: CompactLayout {
        switch lastCompact {
        case .hidden, .music, .openMusic: .besideNotch(sideWidth: MusicMetrics.sideWidth, pillWidth: MusicMetrics.pillWidth)
        case .approval, .completion: .belowNotch(width: 280, height: 24)
        case .lowBattery: .besideNotch(sideWidth: BatteryCompactView.sideWidth, pillWidth: BatteryCompactView.pillWidth)
        case .headphones: .besideNotch(sideWidth: HeadphoneCompactView.sideWidth, pillWidth: HeadphoneCompactView.pillWidth)
        case .focus: .besideNotch(sideWidth: FocusCompactView.sideWidth)
        case .volume, .brightness: .besideNotch(sideWidth: LevelCompactView.sideWidth, pillWidth: LevelCompactView.pillWidth)
        }
    }

    @ViewBuilder private var compactView: some View {
        switch lastCompact {
        case .hidden, .music, .openMusic: MusicCompactView(music: music)
        case .approval:
            AgentPill(state: .attention(headline: "webshop needs approval", overflow: 1, confidence: .providerConfirmed))
        case .completion: AgentPill(state: .completion(text: "recipes is ready"))
        case .lowBattery: BatteryCompactView(battery: BatteryDisplay(event: .low, percent: 20, isCharging: false))
        case .headphones: HeadphoneCompactView(headphones: HeadphoneDisplay(symbolName: "airpods.pro", name: "AirPods Pro", charge: 85))
        case .focus: FocusCompactView(focus: FocusDisplay(mode: .unknown, isOn: true))
        case .volume(let level): LevelCompactView(level: .volume(level))
        case .brightness(let level): LevelCompactView(level: .brightness(level))
        }
    }

    private var openMusic: some View {
        MusicExpandedView(music: music, press: { action in
            switch action {
            case .playPause:
                isPlaying.toggle()
                playhead = Playhead(position: playhead.elapsed(at: .now), date: .now, isMoving: isPlaying, duration: playhead.duration)
            case .previous, .next: seek(to: 0)
            }
        }, seek: seek, openPlayer: {}, openPrivacySettings: {})
    }

    private func seek(to position: TimeInterval) {
        playhead = Playhead(position: position, date: .now, isMoving: isPlaying, duration: playhead.duration)
    }

    private var music: MusicDisplay {
        MusicDisplay(track: Track(title: "Sunday Ferry", artist: "Lighthouse Keepers"), isPlaying: isPlaying,
                     artwork: Self.artwork, tint: Self.tint, playhead: playhead, isOpen: phase == .expanded)
    }

    private static let tint = artwork.flatMap { ArtworkTint(of: $0) }

    /// The made-up cover from the web page: a ferry in front of a low sun.
    private static let artwork: CGImage? = {
        let art = Canvas { context, _ in
            context.fill(Path(CGRect(x: 0, y: 0, width: 52, height: 52)), with: .color(Color(red: 0.96, green: 0.72, blue: 0.63)))
            context.fill(Path(ellipseIn: CGRect(x: 23, y: 15, width: 20, height: 20)), with: .color(Color(red: 0.89, green: 0.28, blue: 0.18)))
            context.fill(Path(CGRect(x: 0, y: 31, width: 52, height: 21)), with: .color(Color(red: 0.13, green: 0.28, blue: 0.31)))
            var ferry = Path(CGRect(x: 14, y: 28, width: 12, height: 5))
            ferry.addLines([CGPoint(x: 8, y: 34), CGPoint(x: 33, y: 34), CGPoint(x: 29, y: 41), CGPoint(x: 12, y: 41)])
            context.fill(ferry, with: .color(.white))
        }.frame(width: 52, height: 52)
        let renderer = ImageRenderer(content: art)
        renderer.scale = 3
        return renderer.cgImage
    }()
}
