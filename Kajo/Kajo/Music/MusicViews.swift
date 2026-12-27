import KajoMusic
import SwiftUI

/// Everything the music views draw.
struct MusicDisplay: Equatable {
    var track = Track(title: "")
    var isPlaying = false
    var artwork: CGImage?
    /// Taken from the artwork. Nil if it has no colour of its own.
    var tint: ArtworkTint?
    /// The last change went to the previous track, so the cover turns the other way.
    var isGoingBack = false
    var isDenied = false
    var playhead = Playhead()

    /// The open and compact views both always exist, so each moves only while it
    /// is the one on screen.
    var isOpen = false
}

/// Proportions follow the music view in the iPhone's Dynamic Island, at about
/// four fifths of its size to suit the Mac's smaller text and controls.
enum MusicMetrics {
    static let width: CGFloat = 300
    static let height: CGFloat = 160
    static let sideWidth: CGFloat = 44
    static let pillWidth: CGFloat = 120
    static let gray = FaintWhite.faint(0.55)
}

struct MusicCompactView: View {
    let music: MusicDisplay

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isBesideNotch) private var isBesideNotch
    @Environment(\.hasBubble) private var hasBubble

    var body: some View {
        HStack {
            ArtworkView(image: music.artwork, isGoingBack: music.isGoingBack, size: 20, radius: 5)
            Spacer()
            WaveformView(isPlaying: music.isPlaying, isMoving: !music.isOpen && !hasBubble && !reduceMotion,
                         tint: music.tint, height: 13, framesPerSecond: 12)
                .modifier(YieldsToBubble())
        }
        .padding(.horizontal, isBesideNotch ? 12 : 9)
        .accessibilityElement()
        .accessibilityLabel("\(music.isPlaying ? "Playing" : "Paused"): \(music.track.title), \(music.track.artist)")
    }
}

struct MusicExpandedView: View {
    let music: MusicDisplay
    let press: (PlaybackControls.Action) -> Void
    let seek: (TimeInterval) -> Void
    let openPlayer: () -> Void
    let openPrivacySettings: () -> Void

    @State private var isScrubbing = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                Button(action: openPlayer) { trackInfo }
                    .buttonStyle(DimmingButtonStyle())
                    .accessibilityHint("Opens the player")
                WaveformView(isPlaying: music.isPlaying && !isScrubbing, isMoving: music.isOpen && !reduceMotion,
                             tint: music.tint, height: 14, framesPerSecond: 30)
                    .padding(.trailing, 4)
            }
            .frame(height: 52)
            .padding(.top, 18)

            ProgressRow(playhead: music.playhead, isMoving: music.isOpen && music.isPlaying,
                        canSeek: !music.isDenied, isScrubbing: $isScrubbing, seek: seek)
                // A new track ends a drag that was meant for the old one.
                .id(music.track)
                .frame(height: 14)
                .padding(.top, 13)

            Group {
                if music.isDenied {
                    permissionNote
                } else {
                    PlaybackControls(isPlaying: music.isPlaying, press: press)
                }
            }
            .frame(height: PlaybackControls.circle)
            .padding(.top, 5)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 18)
        .frame(height: MusicMetrics.height)
    }

    private var trackInfo: some View {
        HStack(spacing: 14) {
            ArtworkView(image: music.artwork, isGoingBack: music.isGoingBack, size: 52, radius: 11)
                .overlay { Color.black.opacity(music.isPlaying ? 0 : 0.4) }
                .scaleEffect(music.isPlaying || reduceMotion ? 1 : 0.85)
                .animation(.spring(response: 0.4, dampingFraction: 0.75), value: music.isPlaying)
            VStack(alignment: .leading, spacing: 1) {
                ScrollingText(text: title, weight: .semibold, color: .faint(1), isMoving: music.isOpen && !reduceMotion)
                ScrollingText(text: music.track.artist, weight: .regular, color: MusicMetrics.gray,
                              isMoving: music.isOpen && !reduceMotion)
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title), \(music.track.artist)")
        // The empty space after a short title belongs to it too.
        .contentShape(.rect)
    }

    private var title: String { music.track.title.isEmpty ? "Unknown track" : music.track.title }

    /// Without permission the buttons could do nothing.
    private var permissionNote: some View {
        HStack {
            Text("Allow Kajo to control Music.").foregroundStyle(MusicMetrics.gray)
            Spacer()
            Button("Open Settings", action: openPrivacySettings)
                .buttonStyle(.plain)
                .fontWeight(.semibold).foregroundStyle(.white)
        }
        .font(.system(size: 11))
    }
}

/// Dims while pressed, and brightens slowly so that even a quick click is seen.
private struct DimmingButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        let isPressed = configuration.isPressed
        configuration.label
            .opacity(isPressed ? 0.6 : 1)
            .animation(.easeOut(duration: isPressed ? 0.05 : 0.45), value: isPressed)
    }
}

/// Time passed, a bar to drag or click, and time left. Empty for a station, which has no end.
private struct ProgressRow: View {
    let playhead: Playhead
    let isMoving: Bool
    let canSeek: Bool
    @Binding var isScrubbing: Bool
    let seek: (TimeInterval) -> Void

    /// Where the pointer is along the bar during a drag, from 0 to 1.
    @GestureState private var dragged: Double?
    @Environment(\.increasesContrast) private var increasesContrast

    var body: some View {
        content
            .onChange(of: dragged != nil) { isScrubbing = $1 }
            .onDisappear { isScrubbing = false }
    }

    @ViewBuilder private var content: some View {
        if let duration = playhead.duration {
            // One timeline whether moving or not. Swapping views when Music
            // pauses would cut off a drag.
            TimelineView(PlayheadSchedule(playhead: playhead, isMoving: isMoving)) { context in
                row(elapsed: playhead.elapsed(at: isMoving ? max(context.date, playhead.date) : .now), duration: duration)
            }
        } else {
            Color.clear
        }
    }

    private func row(elapsed: TimeInterval, duration: TimeInterval) -> some View {
        let isDragging = dragged != nil
        let shown = dragged.map { $0 * duration } ?? elapsed
        return HStack(spacing: 7) {
            Text(time(shown)).frame(minWidth: 22, alignment: .leading)
            GeometryReader { space in
                Capsule().fill(.track(0.15))
                    .overlay {
                        Rectangle().fill(isDragging ? .white : FaintWhite.faint(0.62).color(isIncreased: increasesContrast))
                            .scaleEffect(x: shown / duration, anchor: .leading)
                    }
                    .clipShape(.capsule)
                    .frame(height: isDragging ? 9 : 5)
                    // The bar is thin, so accept clicks a little above and below.
                    .frame(maxHeight: .infinity)
                    .contentShape(.rect)
                    .gesture(scrub(width: space.size.width, duration: duration), isEnabled: canSeek)
            }
            Text("−" + time(duration - shown)).frame(minWidth: 27, alignment: .trailing)
        }
        .font(.system(size: 10, weight: .medium).monospacedDigit())
        .foregroundStyle(isDragging ? .white : MusicMetrics.gray.color(isIncreased: increasesContrast))
        .animation(.spring(response: 0.25, dampingFraction: 0.8), value: isDragging)
        .accessibilityElement(children: .combine)
        .accessibilityAdjustableAction { direction in
            guard canSeek else { return }
            let step: TimeInterval = direction == .increment ? 10 : -10
            seek(min(max(0, elapsed + step), duration))
        }
    }

    private func scrub(width: CGFloat, duration: TimeInterval) -> some Gesture {
        func fraction(_ x: CGFloat) -> Double { width > 0 ? min(max(0, x / width), 1) : 0 }
        return DragGesture(minimumDistance: 0)
            .updating($dragged) { value, dragged, _ in dragged = fraction(value.location.x) }
            .onEnded { seek(fraction($0.location.x) * duration) }
    }

    private func time(_ seconds: TimeInterval) -> String {
        Duration.seconds(seconds.rounded(.down)).formatted(.time(pattern: .minuteSecond))
    }
}

/// Ticks as each second of the track passes, and not at all while it stands still.
private struct PlayheadSchedule: TimelineSchedule {
    let playhead: Playhead
    let isMoving: Bool

    func entries(from startDate: Date, mode: Mode) -> AnyIterator<Date> {
        guard isMoving else { return AnyIterator(CollectionOfOne(startDate).makeIterator()) }
        let trackStart = playhead.date.addingTimeInterval(-playhead.position)
        return AnyIterator(PeriodicTimelineSchedule(from: trackStart, by: 1).entries(from: startDate, mode: mode).makeIterator())
    }
}
