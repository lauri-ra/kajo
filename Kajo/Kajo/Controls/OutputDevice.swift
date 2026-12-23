import AudioToolbox
import CoreAudio
import KajoControls

/// The speakers or headphones sound plays through right now.
struct OutputDevice {
    private let id: AudioObjectID

    /// Looked up for every key press, since it changes with each headset connected.
    static var current: OutputDevice? {
        var id = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout.size(ofValue: id))
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &id) == noErr,
              id != kAudioObjectUnknown else { return nil }
        return OutputDevice(id: id)
    }

    /// Nil when the device has no volume of its own, as with many HDMI displays.
    var volume: VolumeLevel? {
        guard canSet(Self.level), let level: Float32 = read(Self.level) else { return nil }
        let mute: UInt32 = read(Self.mute) ?? 0
        return VolumeLevel(level: Double(level), isMuted: mute != 0)
    }

    /// Returns false if the device refused any of it.
    func apply(_ next: VolumeLevel, from old: VolumeLevel) -> Bool {
        if next.isMuted != old.isMuted {
            guard canSet(Self.mute), write(Self.mute, UInt32(next.isMuted ? 1 : 0)) else { return false }
        }
        return next.level == old.level || write(Self.level, Float32(next.level))
    }

    // The main volume moves all channels together and keeps the balance.
    private static let level = property(kAudioHardwareServiceDeviceProperty_VirtualMainVolume)
    private static let mute = property(kAudioDevicePropertyMute)

    private static func property(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioDevicePropertyScopeOutput,
                                   mElement: kAudioObjectPropertyElementMain)
    }

    private func canSet(_ property: AudioObjectPropertyAddress) -> Bool {
        var property = property, settable = DarwinBoolean(false)
        return AudioObjectHasProperty(id, &property)
            && AudioObjectIsPropertySettable(id, &property, &settable) == noErr && settable.boolValue
    }

    private func read<Value: BitwiseCopyable & ExpressibleByIntegerLiteral>(_ property: AudioObjectPropertyAddress) -> Value? {
        var property = property, value: Value = 0, size = UInt32(MemoryLayout<Value>.size)
        return AudioObjectGetPropertyData(id, &property, 0, nil, &size, &value) == noErr ? value : nil
    }

    private func write<Value: BitwiseCopyable>(_ property: AudioObjectPropertyAddress, _ value: Value) -> Bool {
        var property = property, value = value
        return AudioObjectSetPropertyData(id, &property, 0, nil, UInt32(MemoryLayout<Value>.size), &value) == noErr
    }
}
