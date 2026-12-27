/// The colour a cover is remembered by, made light enough to read on black.
public struct ArtworkTint: Equatable, Sendable {
    public let red: Double
    public let green: Double
    public let blue: Double

    /// Hues are counted in groups. An average of the whole cover would be brown for
    /// nearly all of them.
    private static let hueGroups = 12

    /// How much of the cover must be colourful. A black and white one has specks too.
    private static let leastColour = 0.03

    /// Thin bars in a pure dark blue would hardly show on black.
    private static let leastLuminance = 0.4

    /// Takes red, green, blue and one unused byte for each pixel. A few hundred
    /// pixels are plenty. Nil for a cover without any colour to speak of.
    public init?(rgbx bytes: [UInt8]) {
        var groups = [(weight: Double, red: Double, green: Double, blue: Double)](
            repeating: (0, 0, 0, 0), count: Self.hueGroups)
        let pixels = bytes.count / 4
        for pixel in 0..<pixels {
            let r = Double(bytes[pixel * 4]) / 255, g = Double(bytes[pixel * 4 + 1]) / 255
            let b = Double(bytes[pixel * 4 + 2]) / 255
            let high = max(r, g, b), spread = high - min(r, g, b)
            // Nearly grey or nearly black pixels have a hue only on paper.
            guard spread > 0.12, spread / high > 0.2 else { continue }
            let sector = high == r ? (g - b) / spread : high == g ? 2 + (b - r) / spread : 4 + (r - g) / spread
            let hue = (sector < 0 ? sector + 6 : sector) / 6
            let group = min(Int(hue * Double(Self.hueGroups)), Self.hueGroups - 1)
            groups[group].weight += spread
            groups[group].red += r * spread
            groups[group].green += g * spread
            groups[group].blue += b * spread
        }
        guard pixels > 0, let top = groups.max(by: { $0.weight < $1.weight }),
              top.weight / Double(pixels) >= Self.leastColour else { return nil }

        // Full strength first, which keeps the hue, then as much white as it still needs.
        var colour = [top.red, top.green, top.blue].map { $0 / top.weight }
        let strongest = colour.max() ?? 1
        colour = colour.map { $0 / strongest * max(strongest, 0.9) }
        let luminance = 0.2126 * colour[0] + 0.7152 * colour[1] + 0.0722 * colour[2]
        if luminance < Self.leastLuminance {
            let white = (Self.leastLuminance - luminance) / (1 - luminance)
            colour = colour.map { $0 + (1 - $0) * white }
        }
        (red, green, blue) = (colour[0], colour[1], colour[2])
    }

    public var luminance: Double { 0.2126 * red + 0.7152 * green + 0.0722 * blue }
}
