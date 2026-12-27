import AppKit
import KajoControls

/// Receives special keys before macOS does. Handling one keeps it from macOS,
/// which would otherwise change the level too and show its own display.
///
/// Needs the Accessibility permission. It asks only for the group of events the
/// special keys belong to, so ordinary typing never passes through here.
final class ControlKeyTap: LevelKeys {
    private let keys: Set<ControlKey>

    var onPress: (ControlKey, Bool) -> Bool = { _, _ in false }
    let passesOnUnhandledKeys = true

    /// Called once a handled key is let go, with whether Shift alone was held.
    var onRelease: ((ControlKey, _ withShift: Bool) -> Void)?

    /// Handled keys still down, whose release must not reach macOS either, and
    /// whether Shift alone was held with them.
    private var held: [ControlKey: Bool] = [:]
    private var port: CFMachPort?
    private var source: CFRunLoopSource?

    init(keys: Set<ControlKey>) { self.keys = keys }

    var missingPermission: String? { Self.isAllowed ? nil : "Accessibility" }
    private static var isAllowed: Bool { AXIsProcessTrusted() }

    /// macOS shows its explanation, with a button to the right page in Settings.
    func askForPermission() {
        // The name of a system constant that Swift 6 does not let us read safely.
        _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
    }

    func start() {
        guard port == nil, Self.isAllowed else { return }
        port = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: 1 << CGEventMask(NSEvent.EventType.systemDefined.rawValue),
            callback: { _, type, event, context in
                guard let context else { return Unmanaged.passUnretained(event) }
                let tap = Unmanaged<ControlKeyTap>.fromOpaque(context).takeUnretainedValue()
                let key = NSEvent(cgEvent: event).flatMap {
                    $0.type == .systemDefined && $0.subtype == .screenChanged
                        ? ControlKeyEvent(systemEventData: $0.data1) : nil
                }
                let modifiers = NSEvent.ModifierFlags(rawValue: UInt(event.flags.rawValue))
                // Delivered by the main run loop, where the source is added.
                let isHandled = MainActor.assumeIsolated { tap.receive(type, key, modifiers) }
                return isHandled ? nil : Unmanaged.passUnretained(event)
            },
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        )
        guard let port else { return }
        source = CFMachPortCreateRunLoopSource(nil, port, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
    }

    func stop() {
        if let source { CFRunLoopSourceInvalidate(source) }
        if let port { CFMachPortInvalidate(port) }
        source = nil
        port = nil
        held = [:]
    }

    private func receive(_ type: CGEventType, _ event: ControlKeyEvent?, _ modifiers: NSEvent.ModifierFlags) -> Bool {
        // macOS switches off a tap that once answered too slowly.
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let port, Self.isAllowed { CGEvent.tapEnable(tap: port, enable: true) }
            return false
        }
        guard let event, keys.contains(event.key) else { return false }
        guard event.isDown else {
            guard let withShift = held.removeValue(forKey: event.key) else { return false }
            // Later, because macOS switches off a tap that takes long to answer.
            if let onRelease { DispatchQueue.main.async { onRelease(event.key, withShift) } }
            return true
        }
        // Holding the mute key would otherwise flip it back and forth.
        if event.key == .mute, event.isRepeat { return held[.mute] != nil }
        // Shift and Option together mean small steps, and Shift with a volume key is
        // about its sound. Other combinations have meanings of their own, such as
        // opening the matching settings.
        let extra = modifiers.intersection([.shift, .option, .control, .command])
        let isFine = extra == [.shift, .option]
        let withShift = extra == .shift && [.volumeUp, .volumeDown].contains(event.key)
        let isHandled = (extra.isEmpty || isFine || withShift) && onPress(event.key, isFine)
        held[event.key] = isHandled ? withShift : nil
        return isHandled
    }
}
