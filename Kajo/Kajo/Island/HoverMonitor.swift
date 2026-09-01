import AppKit
import KajoKit

/// Watches where the pointer is and says when the island should be open.
///
/// It deliberately does not use an `NSTrackingArea`. The island's container view
/// answers `nil` to `hitTest` across almost the whole screen so that clicks fall
/// through to whatever is underneath, and whether AppKit still delivers tracking
/// enter and exit events through a view that claims not to be there is not
/// something to bet a headline gesture on. Sampling the pointer's own position
/// has no such doubt attached.
///
/// Two sources, because neither is sufficient alone. A global monitor sees the
/// pointer arriving from anywhere else on screen but is blind to events delivered
/// to Kajo's own window, so it cannot see the pointer leave. A timer sees
/// everything but should not run while nothing is happening. `HoverGate` says
/// which of the two is needed at any moment.
///
/// Nothing here needs a permission: a global *mouse* monitor is unprivileged,
/// unlike a keyboard one.
final class HoverMonitor {

    /// How often the pointer is re-checked while a hover is unfolding. Fine
    /// enough that the dwell and grace land within a frame or two of their stated
    /// durations.
    private static let samplingInterval: Duration = .milliseconds(60)

    private var gate = HoverGate()
    private var monitor: Any?
    private var sampler: Task<Void, Never>?

    /// The area that counts as hovering, in screen coordinates.
    ///
    /// Free to be larger than the drawn island: hover takes nothing away from
    /// anyone, unlike the click regions, so a generous target costs nothing.
    private var region: CGRect = .zero

    private let onChange: (Bool) -> Void

    init(onChange: @escaping (Bool) -> Void) {
        self.onChange = onChange
    }

    /// Call after the island has a frame, so the first sample can already answer
    /// correctly for a pointer that happens to be sitting on the notch.
    func start() {
        monitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged, .rightMouseDragged]) { [weak self] _ in
            MainActor.assumeIsolated { self?.sample() }
        }

        sample()
    }

    func updateRegion(_ rect: CGRect) {
        // No sampling here on purpose. This is called from the middle of laying
        // the island out, and a sample can decide to open or close it, which lays
        // it out again. The timer is already running whenever that decision is
        // pending.
        region = rect
    }

    private func sample() {
        let wasOpen = gate.isOpen

        gate.update(pointerIsInside: region.contains(NSEvent.mouseLocation), now: .now)

        if gate.wantsSampling { startSampling() } else { stopSampling() }
        if gate.isOpen != wasOpen { onChange(gate.isOpen) }
    }

    private func startSampling() {
        guard sampler == nil else { return }

        sampler = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: Self.samplingInterval)
                guard let self else { return }
                sample()
            }
        }
    }

    private func stopSampling() {
        sampler?.cancel()
        sampler = nil
    }
}
