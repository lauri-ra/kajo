import AppKit

/// The short sound macOS makes when the volume changes, if the user has turned it on
/// in Sound settings. macOS makes it only for keys it receives itself.
enum VolumeSound {
    /// Nil if a macOS update has moved the file. Then there is just no sound.
    private static let sound = NSSound(contentsOfFile: "/System/Library/LoginPlugins/BezelServices.loginPlugin"
        + "/Contents/Resources/volume.aiff", byReference: true)

    /// Read each time, since the user can change it while Kajo runs. Off unless set.
    private static var isOn: Bool { UserDefaults.standard.bool(forKey: "com.apple.sound.beep.feedback") }

    /// - Parameter isFlipped: Holding Shift does the opposite of the setting.
    static func play(isFlipped: Bool) {
        guard isOn != isFlipped, let sound else { return }
        sound.stop()
        sound.play()
    }
}
