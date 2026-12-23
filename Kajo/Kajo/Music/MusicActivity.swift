import AppKit
import KajoIsland
import KajoMusic
import SwiftUI

/// Puts Apple Music on the island. The only type that knows both sides.
final class MusicActivity: IslandActivity {
    let id = ActivityID(rawValue: "music")
    let title = "Music"
    let symbolName = "music.note"
    let expandedWidth = MusicMetrics.width
    private(set) var revision = 0

    private let player = MusicPlayer()
    private weak var island: IslandController?
    private var hide: Task<Void, Never>?

    /// Kept after the music stops, so there is something to fade out.
    private var lastShown = MusicDisplay()

    func start(on island: IslandController) {
        self.island = island
        player.onChange = { [weak self] in self?.refresh() }
    }

    /// Nothing is asked of Apple Music, and so no permission, while switched off.
    func enabledDidChange(_ isEnabled: Bool) {
        if isEnabled { player.start() } else { player.stop() }
    }

    func compactView(for content: IslandPresentation.Content) -> AnyView { AnyView(MusicCompactView(music: lastShown)) }

    func expandedView() -> AnyView {
        AnyView(MusicExpandedView(music: lastShown, press: { [weak self] in
            switch $0 {
            case .playPause: self?.player.playPause()
            case .previous: self?.player.skip(.previous)
            case .next: self?.player.skip(.next)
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
        if isOpen { player.ask() }
    }

    private func refresh() {
        let now = Date.now, session = player.session
        var next = lastShown
        next.isPlaying = session.nowPlaying?.isPlaying ?? false
        if let playing = session.nowPlaying {
            next.track = playing.track
            next.artwork = player.artwork
            next.isDenied = player.isDenied
            next.playhead = session.playhead
        }
        if next != lastShown { lastShown = next; revision += 1 }
        island?.change(now: now) {
            $0.setExpanded(session.nowPlaying == nil ? nil : ExpandedContent(
                size: CGSize(width: expandedWidth, height: MusicMetrics.height), hasContent: true), for: id, now: now)
            let isVisible = session.isVisible(at: now)
            $0.setOngoing(isVisible ? OngoingContent(startedAt: session.startedAt ?? now,
                                                     layout: .besideNotch(sideWidth: MusicMetrics.sideWidth)) : nil,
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
