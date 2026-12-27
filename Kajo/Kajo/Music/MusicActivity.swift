import AppKit
import KajoIsland
import KajoMusic
import SwiftUI

/// Puts what is playing on the island, from Apple Music or any other app. The only
/// type that knows both sides.
final class MusicActivity: IslandActivity {
    let id = ActivityID(rawValue: "music")
    let title = "Music"
    let symbolName = "music.note"
    let permission: String? = "macOS will ask to let Kajo control Apple Music."
    let expandedWidth = MusicMetrics.width
    private(set) var revision = 0

    private let appleMusic = MusicPlayer()
    private let otherApp = OtherPlayer()

    private var players: [any Player] { [appleMusic, otherApp] }

    /// The one on the island, which the buttons control.
    private var player: any Player {
        switch PlayerSource.choose(appleMusic: appleMusic.session.nowPlaying, other: otherApp.session.nowPlaying) {
        case .appleMusic: appleMusic
        case .otherApp: otherApp
        }
    }
    private weak var island: IslandController?
    private var hide: Task<Void, Never>?
    private var wentBackAt: Date?

    /// Kept after the music stops, so there is something to fade out.
    private var lastShown = MusicDisplay()

    func start(on island: IslandController) {
        self.island = island
        for player in players { player.onChange = { [weak self] in self?.refresh() } }
        otherApp.onAppleMusicArtwork = { [appleMusic] track, image in appleMusic.offer(image, for: track) }
    }

    /// Nothing is asked of Apple Music, and so no permission, while switched off.
    /// Nor does the helper process for other apps run.
    func enabledDidChange(_ isEnabled: Bool) {
        for player in players { if isEnabled { player.start() } else { player.stop() } }
    }

    func compactView(for content: IslandPresentation.Content) -> AnyView { AnyView(MusicCompactView(music: lastShown)) }

    func bubbleView() -> AnyView { AnyView(MusicBubbleView(music: lastShown)) }

    func expandedView() -> AnyView {
        AnyView(MusicExpandedView(music: lastShown, press: { [weak self] in
            switch $0 {
            case .playPause: self?.player.playPause()
            case .previous:
                self?.wentBackAt = .now
                self?.player.skip(.previous)
            case .next:
                self?.wentBackAt = nil
                self?.player.skip(.next)
            }
        }, seek: { [weak self] in self?.player.seek(to: $0) }, openPlayer: { [weak self] in
            guard let self, player.open() else { return }
            island?.dismiss(id)
        }) {
            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation") {
                NSWorkspace.shared.open(url)
            }
        })
    }

    /// Nothing announces that permission was granted, or that the user jumped
    /// within a track, so check when it matters.
    func expandedViewDidChange(isOpen: Bool, now: Date) {
        lastShown.isOpen = isOpen
        revision += 1
        if isOpen { appleMusic.ask(); otherApp.ask() }
    }

    private func refresh() {
        let now = Date.now, player = player, session = player.session
        var next = lastShown
        next.isPlaying = session.nowPlaying?.isPlaying ?? false
        if let playing = session.nowPlaying {
            if next.track != playing.track {
                // Going back can also just restart the track, which must not count later.
                next.isGoingBack = wentBackAt.map { now.timeIntervalSince($0) < 5 } ?? false
            }
            next.track = playing.track
            if next.artwork !== player.artwork {
                next.artwork = player.artwork
                next.tint = player.artwork.flatMap { ArtworkTint(of: $0) }
            }
            next.isDenied = player.isDenied
            next.playhead = session.playhead
        }
        if next != lastShown { lastShown = next; revision += 1 }
        island?.change(now: now) {
            $0.setExpanded(session.nowPlaying == nil ? nil : ExpandedContent(
                size: CGSize(width: expandedWidth, height: MusicMetrics.height), hasContent: true), for: id, now: now)
            let isVisible = session.isVisible(at: now)
            $0.setOngoing(isVisible ? OngoingContent(startedAt: session.startedAt ?? now,
                                                     layout: .besideNotch(sideWidth: MusicMetrics.sideWidth,
                                                                          pillWidth: MusicMetrics.pillWidth)) : nil,
                          for: id, now: now)
        }
        hide?.cancel()
        guard let deadline = session.hideDeadline, deadline > now else { return }
        hide = Task { [weak self] in
            try? await Task.sleep(for: .seconds(deadline.timeIntervalSince(now)))
            if !Task.isCancelled { self?.refresh() }
        }
    }
}

extension ArtworkTint {
    init?(of image: CGImage) {
        let side = 24
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let isDrawn = pixels.withUnsafeMutableBytes { bytes in
            guard let context = CGContext(data: bytes.baseAddress, width: side, height: side, bitsPerComponent: 8,
                                          bytesPerRow: side * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                          bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return false }
            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard isDrawn else { return nil }
        self.init(rgbx: pixels)
    }
}
