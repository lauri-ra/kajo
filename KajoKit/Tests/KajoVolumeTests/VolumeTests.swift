import KajoVolume
import Testing

@Suite("Volume")
struct VolumeTests {
    private func event(_ code: Int, state: Int, repeats: Int = 0) -> VolumeKeyEvent? {
        VolumeKeyEvent(systemEventData: code << 16 | state << 8 | repeats)
    }

    @Test func readsVolumeKeysAndIgnoresOthers() {
        #expect(event(0, state: 0x0A)?.key == .up)
        #expect(event(1, state: 0x0A, repeats: 1)?.isRepeat == true)
        #expect(event(7, state: 0x0A)?.key == .mute)
        #expect(event(7, state: 0x0B)?.isDown == false)
        for other in [2, 3, 16, 17] { #expect(event(other, state: 0x0A) == nil) }
    }

    @Test func movesOneStepAndStopsAtTheEnds() {
        let half = VolumeLevel(level: 0.5, isMuted: false)
        #expect(half.pressing(.up).level == 9.0 / 16)
        #expect(half.pressing(.down).level == 7.0 / 16)
        #expect(half.pressing(.up, isFine: true).level == 33.0 / 64)
        #expect(VolumeLevel(level: 1, isMuted: false).pressing(.up).level == 1)
        #expect(VolumeLevel(level: 0, isMuted: false).pressing(.down).level == 0)
    }

    /// A device answers with 0.18755 after being set to 0.1875.
    @Test(arguments: [0.18755, 0.18745])
    func aRoundedLevelStillMovesAWholeStep(level: Double) {
        let volume = VolumeLevel(level: level, isMuted: false)
        #expect(volume.pressing(.up).level == 0.25)
        #expect(volume.pressing(.down).level == 0.125)
    }

    @Test func aLevelBetweenStepsGoesToTheNearestOneInThatDirection() {
        let between = VolumeLevel(level: 0.53, isMuted: false)
        #expect(between.pressing(.up).level == 9.0 / 16)
        #expect(between.pressing(.down).level == 0.5)
    }

    @Test func muteKeepsTheLevelAndAnyChangeUnmutes() {
        let muted = VolumeLevel(level: 0.5, isMuted: false).pressing(.mute)
        #expect(muted.audible == 0)
        #expect(muted.pressing(.mute) == VolumeLevel(level: 0.5, isMuted: false))
        #expect(muted.pressing(.up) == VolumeLevel(level: 9.0 / 16, isMuted: false))
    }
}
