/// The special keys that control sound. macOS reports them apart from ordinary
/// typing, packed into one number.
public enum VolumeKey: Int, Equatable, Sendable {
    case up = 0
    case down = 1
    case mute = 7
}

public struct VolumeKeyEvent: Equatable, Sendable {
    public let key: VolumeKey
    public let isDown: Bool

    /// Sent over and over while the key is held.
    public let isRepeat: Bool

    /// Nil for other special keys, such as brightness and playback.
    public init?(systemEventData data: Int) {
        guard let key = VolumeKey(rawValue: (data >> 16) & 0xFFFF) else { return nil }
        self.key = key
        isDown = (data >> 8) & 0xFF == 0x0A
        isRepeat = data & 1 == 1
    }
}
