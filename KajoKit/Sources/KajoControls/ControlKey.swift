/// The special keys that control sound and the display. macOS reports them apart
/// from ordinary typing, packed into one number.
public enum ControlKey: Int, Equatable, Sendable {
    case volumeUp = 0
    case volumeDown = 1
    case brightnessUp = 2
    case brightnessDown = 3
    case mute = 7
}

public struct ControlKeyEvent: Equatable, Sendable {
    public let key: ControlKey
    public let isDown: Bool

    /// Sent over and over while the key is held.
    public let isRepeat: Bool

    /// Nil for other special keys, such as playback.
    public init?(systemEventData data: Int) {
        guard let key = ControlKey(rawValue: (data >> 16) & 0xFFFF) else { return nil }
        self.key = key
        isDown = (data >> 8) & 0xFF == 0x0A
        isRepeat = data & 1 == 1
    }
}
