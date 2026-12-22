import Foundation
import IOKit.ps
import KajoBattery

/// Reads the battery each time macOS says something about it changed.
final class BatteryMonitor {
    var onReading: ((BatteryReading?) -> Void)?
    private var source: CFRunLoopSource?

    func start() {
        guard source == nil else { return }
        let context = Unmanaged.passUnretained(self).toOpaque()
        source = IOPSNotificationCreateRunLoopSource({ context in
            guard let context else { return }
            let monitor = Unmanaged<BatteryMonitor>.fromOpaque(context).takeUnretainedValue()
            // Delivered by the main run loop, where the source is added.
            MainActor.assumeIsolated { monitor.read() }
        }, context)?.takeRetainedValue()
        if let source { CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes) }
        read()
    }

    func stop() {
        if let source { CFRunLoopSourceInvalidate(source) }
        source = nil
    }

    private func read() { onReading?(Self.reading()) }

    /// Nil on a Mac without a battery. Skips other sources, such as a UPS.
    static func reading() -> BatteryReading? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for source in sources {
            guard let details = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  details[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  let current = details[kIOPSCurrentCapacityKey] as? Int,
                  let max = details[kIOPSMaxCapacityKey] as? Int, max > 0 else { continue }
            return BatteryReading(
                percent: Int((Double(current) / Double(max) * 100).rounded()),
                isPluggedIn: details[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue,
                isCharging: details[kIOPSIsChargingKey] as? Bool ?? false
            )
        }
        return nil
    }
}
