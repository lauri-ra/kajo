import AppKit
import KajoControls

/// Reads and sets a display's brightness. Apple offers no public way to do this,
/// so it uses the system's own private framework. Looking it up while running means
/// a macOS update that removes it only leaves the keys to macOS again.
struct DisplayBrightness {
    private typealias Get = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias Set = @convention(c) (CGDirectDisplayID, Float) -> Int32
    private typealias CanChange = @convention(c) (CGDirectDisplayID) -> Bool

    private let display: CGDirectDisplayID
    private let get: Get
    private let set: Set

    /// Whether this version of macOS still has what is needed.
    static var isSupported: Bool { functions != nil }

    /// The display the pointer is on, or another if that one cannot be changed, as
    /// with most displays not made by Apple. Nil if none can.
    static var nearest: DisplayBrightness? {
        guard let functions else { return nil }
        let pointer = NSEvent.mouseLocation
        let screens = NSScreen.screens
        let ordered = screens.filter { NSMouseInRect(pointer, $0.frame, false) } + screens
        let key = NSDeviceDescriptionKey("NSScreenNumber")
        return ordered.lazy.compactMap { $0.deviceDescription[key] as? CGDirectDisplayID }
            .first(where: functions.canChange)
            .map { DisplayBrightness(display: $0, get: functions.get, set: functions.set) }
    }

    /// The level before and after. Nil if the key or the display could not do it.
    func press(_ key: ControlKey, isFine: Bool) -> (old: Double, new: Double)? {
        var level: Float = 0
        guard get(display, &level) == 0 else { return nil }
        let next: Double
        switch key {
        case .brightnessUp: next = LevelStep.up(from: Double(level), isFine: isFine)
        case .brightnessDown: next = LevelStep.down(from: Double(level), isFine: isFine)
        case .volumeUp, .volumeDown, .mute: return nil
        }
        return set(display, Float(next)) == 0 ? (Double(level), next) : nil
    }

    private static let library = dlopen(
        "/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY)

    private static var functions: (get: Get, set: Set, canChange: CanChange)? {
        guard let get = function("DisplayServicesGetBrightness", as: Get.self),
              let set = function("DisplayServicesSetBrightness", as: Set.self),
              let canChange = function("DisplayServicesCanChangeBrightness", as: CanChange.self) else { return nil }
        return (get, set, canChange)
    }

    private static func function<Function>(_ name: String, as type: Function.Type) -> Function? {
        guard let library, let symbol = dlsym(library, name) else { return nil }
        return unsafeBitCast(symbol, to: type)
    }
}
