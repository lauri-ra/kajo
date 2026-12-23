import CoreAudio
import Foundation
import IOKit.ps
import KajoHeadphones
import notify

/// Reads the connected headphones and their charge each time macOS says that
/// either changed. Uses the audio system and the list of charges, because asking
/// Bluetooth itself would need a permission.
final class HeadphoneMonitor {
    var onChange: (() -> Void)?

    private var listener: AudioObjectPropertyListenerBlock?
    private var tokens: [Int32] = []
    private static let system = AudioObjectID(kAudioObjectSystemObject)

    func start() {
        guard listener == nil else { return }
        let listener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            MainActor.assumeIsolated { self?.onChange?() }
        }
        self.listener = listener
        var devices = Self.address(kAudioHardwarePropertyDevices)
        AudioObjectAddPropertyListenerBlock(Self.system, &devices, .main, listener)
        tokens = ["attach", "timeremaining"].compactMap { name in
            var token: Int32 = 0
            let status = notify_register_dispatch("com.apple.system.accpowersources.\(name)", &token, .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.onChange?() }
            }
            return status == NOTIFY_STATUS_OK ? token : nil
        }
    }

    func stop() {
        if let listener {
            var devices = Self.address(kAudioHardwarePropertyDevices)
            AudioObjectRemovePropertyListenerBlock(Self.system, &devices, .main, listener)
        }
        listener = nil
        tokens.forEach { notify_cancel($0) }
        tokens = []
    }

    // MARK: - Connected headphones

    static func connected() -> Set<Headphones> {
        Set(objects(system, address(kAudioHardwarePropertyDevices)).compactMap { device in
            let transport = number(device, kAudioDevicePropertyTransportType)
            guard transport == kAudioDeviceTransportTypeBluetooth || transport == kAudioDeviceTransportTypeBluetoothLE,
                  // Leaves out microphones, which are listed apart, and speakers.
                  objects(device, address(kAudioDevicePropertyStreams, kAudioObjectPropertyScopeOutput)).contains(where: {
                      number($0, kAudioStreamPropertyTerminalType) == kAudioStreamTerminalTypeHeadphones
                  }),
                  let id = text(device, kAudioDevicePropertyDeviceUID) else { return nil }
            return Headphones(audioID: id, name: text(device, kAudioObjectPropertyName) ?? "",
                              audioModel: text(device, kAudioDevicePropertyModelUID) ?? "")
        })
    }

    private static func address(_ selector: AudioObjectPropertySelector,
                                _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    private static func objects(_ object: AudioObjectID, _ property: AudioObjectPropertyAddress) -> [AudioObjectID] {
        var property = property, size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(object, &property, 0, nil, &size) == noErr, size > 0 else { return [] }
        var result = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(object, &property, 0, nil, &size, &result) == noErr else { return [] }
        // Something may have disconnected between the two calls.
        return Array(result.prefix(Int(size) / MemoryLayout<AudioObjectID>.size))
    }

    private static func number(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> UInt32? {
        var property = address(selector), value: UInt32 = 0, size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(object, &property, 0, nil, &size, &value) == noErr ? value : nil
    }

    private static func text(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String? {
        var property = address(selector), value: Unmanaged<CFString>?, size = UInt32(MemoryLayout<CFString?>.size)
        guard AudioObjectGetPropertyData(object, &property, 0, nil, &size, &value) == noErr else { return nil }
        return value?.takeRetainedValue() as String?
    }

    // MARK: - Charge

    private typealias CopySources = @convention(c) (Int32) -> Unmanaged<CFTypeRef>?

    /// Not in Apple's documentation, so looked up while running. Without it, only
    /// the charge is missing.
    private static let copySources = dlsym(dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_LAZY),
                                           "IOPSCopyPowerSourcesByType").map { unsafeBitCast($0, to: CopySources.self) }

    /// Everything wireless that reports a charge, not only headphones.
    static func accessories() -> [[String: Any]] {
        let accessoryType: Int32 = 4
        guard let info = copySources?(accessoryType)?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return [] }
        return sources.compactMap { IOPSGetPowerSourceDescription(info, $0)?.takeUnretainedValue() as? [String: Any] }
    }
}
