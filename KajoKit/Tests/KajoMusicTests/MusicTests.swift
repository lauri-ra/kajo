import Foundation
import KajoMusic
import Testing

private let song = Track(title: "Song", artist: "Artist", album: "Album")
private let other = Track(title: "Other", artist: "Artist", album: "Album")
private func at(_ seconds: TimeInterval) -> Date { Date(timeIntervalSinceReferenceDate: seconds) }
private func playing(_ track: Track = song) -> NowPlaying { NowPlaying(track: track, isPlaying: true) }
private func paused(_ track: Track = song) -> NowPlaying { NowPlaying(track: track, isPlaying: false) }

@Suite("Reading what is playing")
struct NowPlayingTests {
    @Test func readsABroadcast() {
        let info: [AnyHashable: Any] = ["Player State": "Playing", "Name": "Song", "Artist": "Artist",
                                        "Album": "Album", "Total Time": 1000]
        #expect(NowPlaying(broadcast: info) == playing())
    }

    @Test func aStationWithoutAnArtistStillCounts() {
        #expect(NowPlaying(broadcast: ["Player State": "Paused", "Name": "Radio"]) == paused(Track(title: "Radio")))
    }

    @Test func stoppedOrUnexpectedBroadcastsMeanNothingIsPlaying() {
        #expect(NowPlaying(broadcast: ["Player State": "Stopped", "Name": "Song"]) == nil)
        #expect(NowPlaying(broadcast: ["Player State": 1]) == nil)
        #expect(NowPlaying(broadcast: nil) == nil)
    }

    @Test func readsTheScriptsAnswer() {
        #expect(NowPlaying(scriptOutput: "playing\u{1F}Song\u{1F}Artist\u{1F}Album\n") == playing())
        #expect(NowPlaying(scriptOutput: "paused\u{1F}Radio\u{1F}\u{1F}\n") == paused(Track(title: "Radio")))
        #expect(NowPlaying(scriptOutput: "stopped\n") == nil)
        #expect(NowPlaying(scriptOutput: "\n") == nil)
    }
}

@Suite("Following a player")
struct MusicSessionTests {
    @Test func playingMusicStaysAndKeepsItsStartAcrossTracks() {
        var session = MusicSession()
        let first = session.receive(playing(), now: at(0))
        let second = session.receive(playing(other), now: at(200))
        #expect(first && second)
        #expect(session.isVisible(at: at(10_000)))
        #expect(session.startedAt == at(0))
        #expect(session.hideDeadline == nil)
    }

    @Test func pausedMusicLeavesAfterAWhileButIsRemembered() {
        var session = MusicSession()
        session.receive(playing(), now: at(0))
        let changed = session.receive(paused(), now: at(10))
        #expect(!changed)
        #expect(session.isVisible(at: at(39)))
        #expect(!session.isVisible(at: at(40)))
        #expect(session.nowPlaying == paused())
        session.receive(paused(), now: at(35))
        #expect(session.hideDeadline == at(40))
        session.receive(playing(), now: at(100))
        #expect(session.isVisible(at: at(200)))
        #expect(session.startedAt == at(100))
    }

    @Test func musicAlreadyPausedAtLaunchStaysHidden() {
        var session = MusicSession()
        let matches = session.receiveAnswer(paused(), askedAt: 0, now: at(0))
        #expect(matches)
        #expect(!session.isVisible(at: at(0)))
        #expect(session.nowPlaying == paused())
    }

    @Test func aLateAnswerNeverUndoesANewerBroadcast() {
        var session = MusicSession()
        session.receive(playing(), now: at(0))
        let asked = session.changes
        session.receive(playing(other), now: at(1))
        let outdated = session.receiveAnswer(playing(), askedAt: asked, now: at(2))
        #expect(!outdated)
        #expect(session.nowPlaying == playing(other))

        // Paused meanwhile, but the artwork still belongs to this track.
        let askedAgain = session.changes
        session.receive(paused(other), now: at(3))
        let usable = session.receiveAnswer(playing(other), askedAt: askedAgain, now: at(4))
        #expect(usable)
        #expect(session.nowPlaying == paused(other))
    }

    @Test func stoppingClearsEverything() {
        var session = MusicSession()
        session.receive(playing(), now: at(0))
        let asked = session.changes
        session.receive(nil, now: at(5))
        #expect(!session.isVisible(at: at(5)))
        let usable = session.receiveAnswer(playing(), askedAt: asked, now: at(6))
        #expect(!usable)
        #expect(session.nowPlaying == nil)
    }
}
