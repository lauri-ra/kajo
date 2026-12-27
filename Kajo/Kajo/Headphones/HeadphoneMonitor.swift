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

    func start() {
        guard listener == nil else { return }
        let listener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            MainActor.assumeIsolated { self?.onChange?() }
        }
        self.listener = listener
        var devices = AudioObjectPropertyAddress.audio(kAudioHardwarePropertyDevices)
        AudioObjectAddPropertyListenerBlock(.audioSystem, &devices, .main, listener)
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
            var devices = AudioObjectPropertyAddress.audio(kAudioHardwarePropertyDevices)
            AudioObjectRemovePropertyListenerBlock(.audioSystem, &devices, .main, listener)
        }
        listener = nil
        tokens.forEach { notify_cancel($0) }
        tokens = []
    }

    // MARK: - Connected headphones

    static func connected() -> Set<Headphones> {
        Set(AudioObjectID.audioSystem.objects(.audio(kAudioHardwarePropertyDevices)).compactMap { device in
            // Leaves out microphones, which are listed apart, and speakers.
            guard device.isBluetooth, device.playsThroughHeadphones,
                  let id = device.text(.audio(kAudioDevicePropertyDeviceUID)) else { return nil }
            return Headphones(audioID: id, name: device.text(.audio(kAudioObjectPropertyName)) ?? "",
                              audioModel: device.text(.audio(kAudioDevicePropertyModelUID)) ?? "")
        })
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
