import AppKit
import KajoKit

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

    /// The screen the island should live on: the built-in notched display when
    /// there is one, otherwise the main display as a pill. Nil only when the
    /// system reports no screens at all, which happens with the lid shut.
    static func forIsland(among screens: [NSScreen] = NSScreen.screens) -> ScreenMetrics? {
        let candidates = screens.map(ScreenMetrics.init(from:))

        return candidates.first(where: \.hasNotch)
            ?? NSScreen.main.map(ScreenMetrics.init(from:))
            ?? candidates.first
    }
}
