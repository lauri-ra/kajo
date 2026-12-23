import Foundation
import KajoMusic
import Testing

private let song = Track(title: "Song", artist: "Artist", album: "Album")
private let other = Track(title: "Other", artist: "Artist", album: "Album")
private func at(_ seconds: TimeInterval) -> Date { Date(timeIntervalSinceReferenceDate: seconds) }
private func playing(_ track: Track = song, duration: TimeInterval? = nil, position: TimeInterval? = nil) -> NowPlaying {
    NowPlaying(track: track, isPlaying: true, duration: duration, position: position)
}
private func paused(_ track: Track = song, duration: TimeInterval? = nil, position: TimeInterval? = nil) -> NowPlaying {
    NowPlaying(track: track, isPlaying: false, duration: duration, position: position)
}

@Suite("Reading what is playing")
struct NowPlayingTests {
    @Test func readsABroadcast() {
        let info: [AnyHashable: Any] = ["Player State": "Playing", "Name": "Song", "Artist": "Artist",
                                        "Album": "Album", "Total Time": 200_500]
        #expect(NowPlaying(broadcast: info) == playing(duration: 200.5))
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
        #expect(NowPlaying(scriptOutput: "playing\u{1F}Song\u{1F}Artist\u{1F}Album\u{1F}200500\u{1F}1250\n")
            == playing(duration: 200.5, position: 1.25))
        #expect(NowPlaying(scriptOutput: "paused\u{1F}Radio\u{1F}\u{1F}\u{1F}0\u{1F}0\n")
            == paused(Track(title: "Radio"), position: 0))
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

    @Test func thePlayheadMovesOnlyWhilePlaying() {
        var session = MusicSession()
        session.receive(playing(duration: 200), now: at(0))
        #expect(session.playhead.elapsed(at: at(50)) == 50)
        session.receive(paused(duration: 200), now: at(60))
        #expect(session.playhead.elapsed(at: at(500)) == 60)
        session.receive(playing(duration: 200), now: at(600))
        #expect(session.playhead.elapsed(at: at(610)) == 70)
        #expect(session.playhead.elapsed(at: at(9_000)) == 200)
        session.receive(playing(other, duration: 100), now: at(700))
        #expect(session.playhead.elapsed(at: at(705)) == 5)
    }

    @Test func anAnswerCorrectsThePlayhead() {
        var session = MusicSession()
        session.receive(playing(duration: 200), now: at(0))
        _ = session.receiveAnswer(playing(duration: 200, position: 90), askedAt: session.changes, now: at(1))
        #expect(session.playhead.elapsed(at: at(3)) == 92)
    }

    @Test func pressingPauseShowsAtOnceAndIgnoresAnOlderAnswer() {
        var session = MusicSession()
        session.receive(playing(duration: 200), now: at(0))
        let asked = session.changes
        session.expect(isPlaying: false, now: at(10))
        #expect(session.nowPlaying?.isPlaying == false)
        #expect(session.playhead.elapsed(at: at(99)) == 10)
        #expect(session.playhead.duration == 200)
        _ = session.receiveAnswer(playing(position: 10), askedAt: asked, now: at(11))
        #expect(session.nowPlaying?.isPlaying == false)

        // If the press did not work, a later answer says so.
        _ = session.receiveAnswer(playing(position: 14), askedAt: session.changes, now: at(14))
        #expect(session.nowPlaying?.isPlaying == true)
    }

    @Test func jumpingMovesThePlayheadAndOutranksAnOlderAnswer() {
        var session = MusicSession()
        session.receive(playing(duration: 200), now: at(0))
        let asked = session.changes
        session.jump(to: 150, now: at(10))
        #expect(session.playhead.elapsed(at: at(12)) == 152)
        _ = session.receiveAnswer(playing(duration: 200, position: 11), askedAt: asked, now: at(12))
        #expect(session.playhead.elapsed(at: at(12)) == 152)
        session.receive(playing(duration: 200), now: at(13))
        #expect(session.playhead.elapsed(at: at(13)) == 153)
        session.receive(paused(duration: 200), now: at(14))
        session.jump(to: -5, now: at(15))
        #expect(session.playhead.elapsed(at: at(99)) == 0)
        session.jump(to: 900, now: at(16))
        #expect(session.playhead.elapsed(at: at(99)) == 200)
    }

    @Test func theOldStateRepeatedAfterAPressIsIgnored() {
        for start in [playing(duration: 200), paused(duration: 200)] {
            let wanted = !start.isPlaying
            var session = MusicSession()
            session.receive(start, now: at(0))
            session.expect(isPlaying: wanted, now: at(10))
            session.receive(start, now: at(10.5))
            #expect(session.nowPlaying?.isPlaying == wanted)
            session.receive(NowPlaying(track: song, isPlaying: wanted, duration: 200), now: at(12))
            session.receive(start, now: at(12.5))
            #expect(session.nowPlaying?.isPlaying == wanted)
            session.receive(start, now: at(14))
            #expect(session.nowPlaying?.isPlaying == start.isPlaying)
        }
    }

    @Test func aNewTrackMakesThePressIrrelevant() {
        var session = MusicSession()
        session.receive(playing(), now: at(0))
        session.expect(isPlaying: false, now: at(10))
        session.receive(playing(other), now: at(11))
        #expect(session.nowPlaying == playing(other))
        session.receive(paused(other), now: at(12))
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

@Suite("Playback in other apps")
struct SystemPlaybackTests {
    private func read(_ json: String) -> (playback: SystemPlayback?, artwork: Data?)? { SystemPlayback.read(Data(json.utf8)) }

    @Test func readsAReport() throws {
        let report = try #require(read("""
            {"app":"com.spotify.client","isPlaying":true,"title":"Song","artist":"Artist","album":"Album",
             "duration":200.5,"position":12.25,"artwork":"AQI="}
            """))
        #expect(report.playback?.app == "com.spotify.client")
        #expect(report.playback?.nowPlaying == playing(duration: 200.5, position: 12.25))
        #expect(report.artwork == Data([1, 2]))
    }

    @Test func aVideoMayHaveOnlyATitle() throws {
        let report = try #require(read(#"{"app":"com.google.Chrome","isPlaying":false,"title":"Video"}"#))
        #expect(report.playback?.nowPlaying == paused(Track(title: "Video")))
        #expect(report.artwork == nil)
    }

    @Test func tellsMissingArtworkFromUnchangedArtwork() throws {
        let report = try #require(read(#"{"app":"a","isPlaying":true,"title":"Song","artwork":""}"#))
        #expect(report.artwork == Data())
    }

    @Test func nothingPlayingAndNonsenseAreNotTheSame() throws {
        let nothing = try #require(read(#"{"isPlaying":false}"#))
        #expect(nothing.playback == nil)
        let untitled = try #require(read(#"{"app":"a","isPlaying":true,"title":""}"#))
        #expect(untitled.playback != nil && untitled.playback?.nowPlaying == nil)
        #expect(read("oops") == nil)
    }

    @Test func theCurrentPlayerIsShownUnlessOnlyAppleMusicPlays() {
        #expect(PlayerSource.choose(appleMusic: nil, other: nil) == .appleMusic)
        #expect(PlayerSource.choose(appleMusic: playing(), other: nil) == .appleMusic)
        #expect(PlayerSource.choose(appleMusic: playing(), other: playing(other)) == .otherApp)
        #expect(PlayerSource.choose(appleMusic: paused(), other: paused(other)) == .otherApp)
        #expect(PlayerSource.choose(appleMusic: playing(), other: paused(other)) == .appleMusic)
    }

    @Test func commandsAreSentAsLines() {
        #expect(PlayerCommand.pause.reporterLine == "pause\n")
        #expect(PlayerCommand.seek(61.5).reporterLine == "seek 61.50\n")
    }
}
