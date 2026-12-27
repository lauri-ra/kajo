import KajoMusic
import Testing

@Suite struct TrackTests {
    private let song = Track(title: "Ferry", artist: "Keepers", album: "Sunday")

    @Test func oneDifferenceInNamingIsStillTheSameSong() {
        #expect(song.isSameSong(as: Track(title: "Ferry", artist: "Keepers", album: "Sunday - Single")))
        #expect(song.isSameSong(as: Track(title: "Ferry", artist: "Keepers & Friends", album: "Sunday")))
    }

    @Test func anotherTitleOrAnotherVersionIsNot() {
        #expect(!song.isSameSong(as: Track(title: "Harbour", artist: "Keepers", album: "Sunday")))
        #expect(!song.isSameSong(as: Track(title: "Ferry", artist: "Others", album: "Covers")))
        #expect(!Track(title: "Ferry", artist: "A").isSameSong(as: Track(title: "Ferry", artist: "B")))
    }
}
