import KajoControls

/// Where the presses that change a level come from.
protocol LevelKeys: AnyObject {
    /// Called with each press and repeat. Returns whether the key was handled.
    var onPress: (_ key: ControlKey, _ isFine: Bool) -> Bool { get set }

    /// Whether a key Kajo does not handle still reaches macOS.
    var passesOnUnhandledKeys: Bool { get }

    /// The macOS permission still needed, if any.
    var missingPermission: String? { get }
    func askForPermission()

    func start()
    func stop()
}
