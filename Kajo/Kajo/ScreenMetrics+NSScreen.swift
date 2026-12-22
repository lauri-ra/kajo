import AppKit
import KajoIsland

extension ScreenMetrics {

    /// Reads one screen. This is deliberately the only place in Kajo that touches
    /// `NSScreen`: everything downstream works on the plain value, so island
    /// placement can be tested without a display attached.
    ///
    /// The values change with resolution and scaling, so whatever holds the
    /// result has to rebuild it on `NSApplication.didChangeScreenParametersNotification`.
    init(from screen: NSScreen) {
        self.init(
            frame: screen.frame,
            visibleFrame: screen.visibleFrame,
            auxiliaryTopLeftArea: screen.auxiliaryTopLeftArea,
            auxiliaryTopRightArea: screen.auxiliaryTopRightArea,
            safeAreaTop: screen.safeAreaInsets.top
        )
    }

    /// The first screen owns the system menu bar. Unlike NSScreen.main, it does
    /// not follow whichever application currently has keyboard focus.
    static func forIsland(displayID: UInt32? = nil, among screens: [NSScreen] = NSScreen.screens) -> ScreenMetrics? {
        let selected = screens.first { screenID($0) == displayID } ?? screens.first
        return selected.map(ScreenMetrics.init(from:))
    }

    static func screenID(_ screen: NSScreen) -> UInt32? {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }
}
