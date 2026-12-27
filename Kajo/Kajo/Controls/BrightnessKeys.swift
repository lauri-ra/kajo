import AppKit
import Carbon.HIToolbox
import KajoControls

/// Receives the brightness keys of keyboards that send them like ordinary typing, as
/// the Magic Keyboard does. `ControlKeyTap` would have to see everything typed to catch
/// those. Asking for them as global shortcuts gets these two alone, and needs no
/// permission. A MacBook's own keyboard sends special keys, which the tap receives.
final class BrightnessKeys: LevelKeys {
    var onPress: (ControlKey, Bool) -> Bool = { _, _ in false }

    /// macOS never sees a key that is registered as a shortcut.
    let passesOnUnhandledKeys = false
    let missingPermission: String? = nil

    private struct Shortcut {
        let key: ControlKey
        let code: UInt32
        let isFine: Bool
    }

    /// Other modifiers are left out, so macOS keeps their meanings.
    private static let shortcuts = [
        Shortcut(key: .brightnessUp, code: 144, isFine: false),
        Shortcut(key: .brightnessDown, code: 145, isFine: false),
        Shortcut(key: .brightnessUp, code: 144, isFine: true),
        Shortcut(key: .brightnessDown, code: 145, isFine: true),
    ]
    private static let signature: OSType = 0x4B41_4A4F // "KAJO"

    private var registered: [EventHotKeyRef] = []
    private var handler: EventHandlerRef?
    private var heldIndex: Int?
    private var repeating: Timer?

    func askForPermission() {}

    func start() {
        // Without a way to set the brightness, the keys are better left to macOS.
        guard handler == nil, DisplayBrightness.isSupported else { return }
        let events = [kEventHotKeyPressed, kEventHotKeyReleased].map {
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32($0))
        }
        InstallEventHandler(GetEventDispatcherTarget(), { _, event, context in
            var id = EventHotKeyID()
            guard let event, let context,
                  GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                    nil, MemoryLayout<EventHotKeyID>.size, nil, &id) == noErr
            else { return OSStatus(eventNotHandledErr) }
            let keys = Unmanaged<BrightnessKeys>.fromOpaque(context).takeUnretainedValue()
            let index = Int(id.id), isDown = GetEventKind(event) == UInt32(kEventHotKeyPressed)
            // Delivered by the main event loop.
            MainActor.assumeIsolated { isDown ? keys.press(index) : keys.release(index) }
            return noErr
        }, events.count, events, Unmanaged.passUnretained(self).toOpaque(), &handler)

        for (index, shortcut) in Self.shortcuts.enumerated() {
            var reference: EventHotKeyRef?
            RegisterEventHotKey(shortcut.code, shortcut.isFine ? UInt32(shiftKey | optionKey) : 0,
                                EventHotKeyID(signature: Self.signature, id: UInt32(index)),
                                GetEventDispatcherTarget(), 0, &reference)
            if let reference { registered.append(reference) }
        }
    }

    func stop() {
        endHold()
        registered.forEach { UnregisterEventHotKey($0) }
        registered = []
        if let handler { RemoveEventHandler(handler) }
        handler = nil
    }

    private func press(_ index: Int) {
        guard Self.shortcuts.indices.contains(index), heldIndex != index else { return }
        endHold()
        heldIndex = index
        let shortcut = Self.shortcuts[index]
        _ = onPress(shortcut.key, shortcut.isFine)

        // Shortcuts do not repeat while held, so this does, at the speed set for typing.
        let timer = Timer(fire: Date.now.addingTimeInterval(NSEvent.keyRepeatDelay),
                          interval: max(NSEvent.keyRepeatInterval, 0.02), repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.repeatPress() }
        }
        RunLoop.main.add(timer, forMode: .common)
        repeating = timer
    }

    private func repeatPress() {
        guard let heldIndex else { return endHold() }
        let shortcut = Self.shortcuts[heldIndex]
        // A release can get lost, for example when the Mac goes to sleep.
        guard CGEventSource.keyState(.hidSystemState, key: CGKeyCode(shortcut.code)) else { return endHold() }
        _ = onPress(shortcut.key, shortcut.isFine)
    }

    private func release(_ index: Int) {
        if heldIndex == index { endHold() }
    }

    private func endHold() {
        repeating?.invalidate()
        repeating = nil
        heldIndex = nil
    }
}
