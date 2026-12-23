import AppKit
import KajoVolume

/// Receives the volume keys before macOS does. Handling one keeps it from macOS,
/// which would otherwise change the volume too and show its own display.
///
/// Needs the Accessibility permission. It asks only for the group of events the
/// special keys belong to, so ordinary typing never passes through here.
final class VolumeKeyTap {
    /// Returns whether the key was handled. If not, macOS gets it as usual.
    private let onPress: (VolumeKey, NSEvent.ModifierFlags) -> Bool

    /// Handled keys still down, whose release must not reach macOS either.
    private var held: Set<VolumeKey> = []
    private var port: CFMachPort?
    private var source: CFRunLoopSource?

    init(onPress: @escaping (VolumeKey, NSEvent.ModifierFlags) -> Bool) { self.onPress = onPress }

    static var isAllowed: Bool { AXIsProcessTrusted() }

    /// macOS shows its explanation, with a button to the right page in Settings.
    static func askForPermission() {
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
                let tap = Unmanaged<VolumeKeyTap>.fromOpaque(context).takeUnretainedValue()
                let key = NSEvent(cgEvent: event).flatMap {
                    $0.type == .systemDefined && $0.subtype == .screenChanged
                        ? VolumeKeyEvent(systemEventData: $0.data1) : nil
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
        held = []
    }

    private func receive(_ type: CGEventType, _ event: VolumeKeyEvent?, _ modifiers: NSEvent.ModifierFlags) -> Bool {
        // macOS switches off a tap that once answered too slowly.
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let port, Self.isAllowed { CGEvent.tapEnable(tap: port, enable: true) }
            return false
        }
        guard let event else { return false }
        guard event.isDown else { return held.remove(event.key) != nil }
        // Holding the mute key would otherwise flip it back and forth.
        if event.key == .mute, event.isRepeat { return held.contains(.mute) }
        let isHandled = onPress(event.key, modifiers)
        if isHandled { held.insert(event.key) } else { held.remove(event.key) }
        return isHandled
    }
}
