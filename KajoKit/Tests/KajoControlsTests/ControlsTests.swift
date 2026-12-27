import KajoControls
import Testing

@Suite("Volume and brightness keys")
struct ControlsTests {
    private func event(_ code: Int, state: Int, repeats: Int = 0) -> ControlKeyEvent? {
        ControlKeyEvent(systemEventData: code << 16 | state << 8 | repeats)
    }

    @Test func readsControlKeysAndIgnoresOthers() {
        #expect(event(0, state: 0x0A)?.key == .volumeUp)
        #expect(event(1, state: 0x0A, repeats: 1)?.isRepeat == true)
        #expect(event(7, state: 0x0A)?.key == .mute)
        #expect(event(7, state: 0x0B)?.isDown == false)
        #expect(event(2, state: 0x0A)?.key == .brightnessUp)
        #expect(event(3, state: 0x0A)?.key == .brightnessDown)
        for other in [4, 16, 17] { #expect(event(other, state: 0x0A) == nil) }
    }

    @Test func movesOneStepAndStopsAtTheEnds() {
        let half = VolumeLevel(level: 0.5, isMuted: false)
        #expect(half.pressing(.volumeUp)?.level == 9.0 / 16)
        #expect(half.pressing(.volumeDown)?.level == 7.0 / 16)
        #expect(half.pressing(.volumeUp, isFine: true)?.level == 33.0 / 64)
        #expect(VolumeLevel(level: 1, isMuted: false).pressing(.volumeUp)?.level == 1)
        #expect(VolumeLevel(level: 0, isMuted: false).pressing(.volumeDown)?.level == 0)
    }

    /// A device answers with 0.18755 after being set to 0.1875.
    @Test(arguments: [0.18755, 0.18745])
    func aRoundedLevelStillMovesAWholeStep(level: Double) {
        let volume = VolumeLevel(level: level, isMuted: false)
        #expect(volume.pressing(.volumeUp)?.level == 0.25)
        #expect(volume.pressing(.volumeDown)?.level == 0.125)
    }

    @Test func aLevelBetweenStepsGoesToTheNearestOneInThatDirection() {
        let between = VolumeLevel(level: 0.53, isMuted: false)
        #expect(between.pressing(.volumeUp)?.level == 9.0 / 16)
        #expect(between.pressing(.volumeDown)?.level == 0.5)
    }

    @Test func muteKeepsTheLevelAndAnyChangeUnmutes() throws {
        let muted = try #require(VolumeLevel(level: 0.5, isMuted: false).pressing(.mute))
        #expect(muted.audible == 0)
        #expect(muted.pressing(.mute) == VolumeLevel(level: 0.5, isMuted: false))
        #expect(muted.pressing(.volumeUp) == VolumeLevel(level: 9.0 / 16, isMuted: false))
    }

    /// A device answers with 0.9999 after being set to 1.
    @Test func onlyAKeyThatAsksForMoreThanThereIsReachesTheLimit() {
        for level in [1, 0.9999] { #expect(LevelLimit(pressing: .volumeUp, at: level) == .maximum) }
        #expect(LevelLimit(pressing: .brightnessDown, at: 0) == .minimum)
        #expect(LevelLimit(pressing: .volumeDown, at: 1) == nil)
        #expect(LevelLimit(pressing: .brightnessUp, at: 0) == nil)
        #expect(LevelLimit(pressing: .volumeUp, at: 63.0 / 64) == nil)
        #expect(LevelLimit(pressing: .volumeDown, at: 1.0 / 64) == nil)
        for level in [0.0, 1] { #expect(LevelLimit(pressing: .mute, at: level) == nil) }
    }

    @Test func brightnessKeysLeaveTheVolumeAlone() {
        #expect(VolumeLevel(level: 0.5, isMuted: false).pressing(.brightnessUp) == nil)
    }
}
