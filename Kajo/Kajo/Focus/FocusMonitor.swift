import Foundation
import KajoFocus

/// Notices Focus turning on and off. macOS announces both, but not which Focus,
/// so each announcement is followed by one look in the system log.
final class FocusMonitor: NSObject {
    /// Called with whether a Focus is on now, and what the log says about it.
    var onChange: ((_ isOn: Bool, FocusChange?) -> Void)?

    private var isStarted = false
    private var lookup: Task<Void, Never>?

    func start() {
        guard !isStarted else { return }
        isStarted = true
        // Kajo is never the active app, and by default macOS holds announcements
        // back from inactive apps.
        for (name, selector) in [("Enabled", #selector(turnedOn)), ("Disabled", #selector(turnedOff))] {
            DistributedNotificationCenter.default().addObserver(
                self, selector: selector, name: Notification.Name("_NSDoNotDisturb\(name)Notification"),
                object: nil, suspensionBehavior: .deliverImmediately)
        }
    }

    func stop() {
        isStarted = false
        lookup?.cancel()
        DistributedNotificationCenter.default().removeObserver(self)
    }

    @objc private func turnedOn() { report(isOn: true) }
    @objc private func turnedOff() { report(isOn: false) }

    private func report(isOn: Bool) {
        lookup?.cancel()
        lookup = Task { [weak self] in
            var change = await Self.lastChange()
            // The line can be written just after the announcement.
            if change.map({ ($0.current != nil) == isOn }) != true, !Task.isCancelled { change = await Self.lastChange() }
            guard !Task.isCancelled, let self, isStarted else { return }
            onChange?(isOn, change.flatMap { ($0.current != nil) == isOn ? $0 : nil })
        }
    }

    private nonisolated static func lastChange() async -> FocusChange? {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async { continuation.resume(returning: readLog()) }
        }
    }

    /// Takes most of a second, so never call this on the main thread.
    private nonisolated static func readLog() -> FocusChange? {
        let process = Process(), output = Pipe()
        process.executableURL = URL(filePath: "/usr/bin/log")
        process.arguments = ["show", "--last", "10s", "--style", "ndjson", "--predicate",
                             "process == 'donotdisturbd' AND eventMessage BEGINSWITH '\(FocusChange.logMessage)'"]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return nil }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return FocusChange.last(in: data)
    }
}
