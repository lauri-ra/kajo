import KajoMusic
import SwiftUI

/// Everything the music views draw.
struct MusicDisplay: Equatable {
    var track = Track(title: "")
    var isPlaying = false
    var artwork: CGImage?
    var isDenied = false
}

enum MusicMetrics {
    static let width: CGFloat = 340
    static let sideWidth: CGFloat = 44
    static let rowHeight: CGFloat = 80
    static let noteHeight: CGFloat = 40

    static func height(isDenied: Bool) -> CGFloat { rowHeight + (isDenied ? noteHeight : 0) }
}

struct MusicCompactView: View {
    let music: MusicDisplay

    var body: some View {
        HStack {
            ArtworkView(image: music.artwork, size: 20, radius: 5)
            Spacer()
            // Still, because animating it would keep the Mac awake all day.
            Image(systemName: music.isPlaying ? "waveform" : "pause.fill")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white.opacity(music.isPlaying ? 0.9 : 0.5))
                .frame(width: 20)
        }
        .padding(.horizontal, 12)
        .accessibilityElement()
        .accessibilityLabel("\(music.isPlaying ? "Playing" : "Paused"): \(music.track.title), \(music.track.artist)")
    }
}

struct MusicExpandedView: View {
    let music: MusicDisplay
    let openPrivacySettings: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                ArtworkView(image: music.artwork, size: 52, radius: 8)
                VStack(alignment: .leading, spacing: 2) {
                    Text(music.track.title.isEmpty ? "Unknown track" : music.track.title)
                        .font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                    ForEach([music.track.artist, music.track.album].filter { !$0.isEmpty }, id: \.self) {
                        Text($0).font(.system(size: 11)).foregroundStyle(.white.opacity(0.6))
                    }
                }
                .lineLimit(1)
                Spacer(minLength: 0)
                if !music.isPlaying {
                    Image(systemName: "pause.fill").foregroundStyle(.white.opacity(0.5))
                        .accessibilityLabel("Paused")
                }
            }
            .frame(height: MusicMetrics.rowHeight)
            if music.isDenied {
                HStack {
                    Text("Kajo needs permission to show artwork.")
                        .font(.system(size: 11)).foregroundStyle(.white.opacity(0.6))
                    Spacer()
                    Button("Open Settings", action: openPrivacySettings)
                        .buttonStyle(.plain)
                        .font(.system(size: 11, weight: .semibold)).foregroundStyle(.white)
                }
                .frame(height: MusicMetrics.noteHeight, alignment: .top)
            }
        }
        .padding(.horizontal, 16)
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
