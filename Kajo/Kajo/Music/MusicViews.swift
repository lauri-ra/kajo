import KajoMusic
import SwiftUI

/// Everything the music views draw.
struct MusicDisplay: Equatable {
    var track = Track(title: "")
    var isPlaying = false
    var artwork: CGImage?
    var isDenied = false
    var playhead = Playhead()

    /// Movement stops while closed. The view still exists then, and would keep
    /// the Mac awake drawing something invisible.
    var isOpen = false
}

/// Proportions follow the music view in the iPhone's Dynamic Island, at about
/// four fifths of its size to suit the Mac's smaller text and controls.
enum MusicMetrics {
    static let width: CGFloat = 300
    static let height: CGFloat = 160
    static let sideWidth: CGFloat = 44
    static let gray = Color.white.opacity(0.55)
}

struct MusicCompactView: View {
    let music: MusicDisplay

    var body: some View {
        HStack {
            ArtworkView(image: music.artwork, size: 20, radius: 5)
            Spacer()
            // Still, because animating it would keep the Mac awake all day.
            WaveformView(isPlaying: music.isPlaying, isMoving: false, height: 13)
        }
        .padding(.horizontal, 12)
        .accessibilityElement()
        .accessibilityLabel("\(music.isPlaying ? "Playing" : "Paused"): \(music.track.title), \(music.track.artist)")
    }
}

struct MusicExpandedView: View {
    let music: MusicDisplay
    let press: (PlaybackControls.Action) -> Void
    let openPrivacySettings: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                ArtworkView(image: music.artwork, size: 52, radius: 11)
                    .overlay { Color.black.opacity(music.isPlaying ? 0 : 0.4) }
                    .scaleEffect(music.isPlaying || reduceMotion ? 1 : 0.85)
                    .animation(.spring(response: 0.4, dampingFraction: 0.75), value: music.isPlaying)
                VStack(alignment: .leading, spacing: 1) {
                    Text(music.track.title.isEmpty ? "Unknown track" : music.track.title)
                        .fontWeight(.semibold).foregroundStyle(.white)
                    Text(music.track.artist).foregroundStyle(MusicMetrics.gray)
                }
                .font(.system(size: 13))
                .lineLimit(1)
                Spacer(minLength: 0)
                WaveformView(isPlaying: music.isPlaying, isMoving: music.isOpen && !reduceMotion, height: 14)
                    .padding(.trailing, 4)
            }
            .frame(height: 52)
            .padding(.top, 18)

            ProgressRow(playhead: music.playhead, isMoving: music.isOpen && music.isPlaying)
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

/// Time passed, a bar, and time left. Empty for a station, which has no end.
private struct ProgressRow: View {
    let playhead: Playhead
    let isMoving: Bool

    var body: some View {
        if let duration = playhead.duration {
            if isMoving {
                // Ticks as each second of the track passes.
                TimelineView(.periodic(from: playhead.date.addingTimeInterval(-playhead.position), by: 1)) { context in
                    row(elapsed: playhead.elapsed(at: max(context.date, playhead.date)), duration: duration)
                }
            } else {
                row(elapsed: playhead.elapsed(at: .now), duration: duration)
            }
        } else {
            Color.clear
        }
    }

    private func row(elapsed: TimeInterval, duration: TimeInterval) -> some View {
        HStack(spacing: 7) {
            Text(time(elapsed)).frame(minWidth: 22, alignment: .leading)
            Capsule().fill(.white.opacity(0.15))
                .overlay {
                    Rectangle().fill(.white.opacity(0.62)).scaleEffect(x: elapsed / duration, anchor: .leading)
                }
                .clipShape(.capsule)
                .frame(height: 5)
            Text("−" + time(duration - elapsed)).frame(minWidth: 27, alignment: .trailing)
        }
        .font(.system(size: 10, weight: .medium).monospacedDigit())
        .foregroundStyle(MusicMetrics.gray)
        .accessibilityElement(children: .combine)
    }

    private func time(_ seconds: TimeInterval) -> String {
        Duration.seconds(seconds.rounded(.down)).formatted(.time(pattern: .minuteSecond))
    }
}

private struct ArtworkView: View {
    let image: CGImage?
    let size: CGFloat
    let radius: CGFloat

    var body: some View {
        ZStack {
            if let image {
                Image(decorative: image, scale: 1).resizable().scaledToFill()
            } else {
                Rectangle().fill(.white.opacity(0.15))
                Image(systemName: "music.note").font(.system(size: size * 0.45)).foregroundStyle(.white.opacity(0.6))
            }
        }
        .frame(width: size, height: size)
        .clipShape(.rect(cornerRadius: radius, style: .continuous))
    }
}
