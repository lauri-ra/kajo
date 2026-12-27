import CoreAudio
import Foundation

/// Reading what the audio system says about its devices. Each answer is nil, or
/// empty, for something the device does not have.
extension AudioObjectID {
    static let audioSystem = AudioObjectID(kAudioObjectSystemObject)

    func number(_ property: AudioObjectPropertyAddress) -> UInt32? {
        var property = property, value: UInt32 = 0, size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(self, &property, 0, nil, &size, &value) == noErr ? value : nil
    }

    func text(_ property: AudioObjectPropertyAddress) -> String? {
        var property = property, value: Unmanaged<CFString>?, size = UInt32(MemoryLayout<CFString?>.size)
        guard AudioObjectGetPropertyData(self, &property, 0, nil, &size, &value) == noErr else { return nil }
        return value?.takeRetainedValue() as String?
    }

    func objects(_ property: AudioObjectPropertyAddress) -> [AudioObjectID] {
        var property = property, size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(self, &property, 0, nil, &size) == noErr, size > 0 else { return [] }
        var result = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(self, &property, 0, nil, &size, &result) == noErr else { return [] }
        // Something may have disconnected between the two calls.
        return Array(result.prefix(Int(size) / MemoryLayout<AudioObjectID>.size))
    }

    /// Whether sound leaves the device through headphones, not speakers.
    var playsThroughHeadphones: Bool {
        objects(.audio(kAudioDevicePropertyStreams, kAudioObjectPropertyScopeOutput)).contains {
            $0.number(.audio(kAudioStreamPropertyTerminalType)) == kAudioStreamTerminalTypeHeadphones
        }
    }

    var isBluetooth: Bool {
        [kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE]
            .contains(number(.audio(kAudioDevicePropertyTransportType)))
    }
}

extension AudioObjectPropertyAddress {
    static func audio(_ selector: AudioObjectPropertySelector,
                      _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> Self {
        Self(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }
}
