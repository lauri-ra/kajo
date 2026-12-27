import SwiftUI

/// The cover alone, for when another activity has the island.
struct MusicBubbleView: View {
    let music: MusicDisplay

    var body: some View {
        ArtworkView(image: music.artwork, isGoingBack: music.isGoingBack, size: 20, radius: 10)
            .opacity(music.isPlaying ? 1 : 0.5)
    }
}
