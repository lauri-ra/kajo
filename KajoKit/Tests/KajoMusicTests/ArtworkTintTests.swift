import KajoMusic
import Testing

@Suite struct ArtworkTintTests {
    private func cover(_ parts: (count: Int, UInt8, UInt8, UInt8)...) -> [UInt8] {
        parts.flatMap { part in (0..<part.count).flatMap { _ in [part.1, part.2, part.3, 255] } }
    }

    @Test func picksTheMostCommonColourInsteadOfAnAverage() throws {
        let tint = try #require(ArtworkTint(rgbx: cover((60, 220, 40, 30), (40, 30, 60, 200))))
        #expect(tint.red > tint.green && tint.red > tint.blue)
    }

    @Test func ignoresABlackBackground() throws {
        let tint = try #require(ArtworkTint(rgbx: cover((80, 5, 5, 8), (20, 30, 200, 90))))
        #expect(tint.green > tint.red && tint.green > tint.blue)
    }

    @Test(arguments: [UInt8(0), 128, 255]) func aGreyCoverHasNone(level: UInt8) {
        #expect(ArtworkTint(rgbx: cover((100, level, level, level))) == nil)
    }

    @Test func aSpeckOfColourIsNotEnough() {
        #expect(ArtworkTint(rgbx: cover((99, 200, 200, 200), (1, 255, 0, 0))) == nil)
    }

    @Test func darkBlueBecomesReadable() throws {
        let tint = try #require(ArtworkTint(rgbx: cover((100, 5, 10, 70))))
        #expect(tint.luminance >= 0.399)
        #expect(tint.blue > tint.red && tint.blue > tint.green)
        #expect(max(tint.red, tint.green, tint.blue) <= 1)
    }

    @Test func anEmptyCoverHasNone() { #expect(ArtworkTint(rgbx: []) == nil) }
}
