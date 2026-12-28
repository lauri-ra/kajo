import AppKit
import KajoIsland

/// Watches for sideways trackpad swipes over the open island. The open view
/// scrolls vertically and would take the whole gesture for itself, so events
/// are held back until it is clear which way the fingers are going.
final class SwipeMonitor {
    private var gate = SwipeGate()
    private var held: [NSEvent] = []
    private var isTracking = false
    private var monitor: Any?
    private let isActive: (NSEvent) -> Bool

    /// Called while the fingers move sideways.
    private let onMove: (inout SwipeGate) -> Void

    /// Called when they lift, with whether that switches over a distance.
    private let onEnd: (_ switches: (CGFloat) -> Bool) -> Void

    init(isActive: @escaping (NSEvent) -> Bool, onMove: @escaping (inout SwipeGate) -> Void,
         onEnd: @escaping ((CGFloat) -> Bool) -> Void) {
        self.isActive = isActive
        self.onMove = onMove
        self.onEnd = onEnd
    }

    func start() {
        monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            let isUsedUp = MainActor.assumeIsolated { self?.receive(event) ?? false }
            return isUsedUp ? nil : event
        }
    }

    /// Returns whether the event was used up. A mouse wheel reports no phases
    /// and always just scrolls.
    func receive(_ event: NSEvent) -> Bool {
        // Fingers that only rest on the trackpad report that a gesture may begin. The
        // last one is over by then, and must not be taken up again where it ended.
        if event.phase == .mayBegin || event.phase == .began {
            isTracking = event.phase == .began && isActive(event)
            gate.begin()
            held = []
        }
        guard isTracking, !event.phase.isEmpty || !event.momentumPhase.isEmpty else { return false }

        let wasUndecided = gate.axis == .undecided
        if !event.phase.isEmpty {
            // The setting for natural scrolling flips the numbers, not the fingers.
            let sign: CGFloat = event.isDirectionInvertedFromDevice ? 1 : -1
            let delta = CGSize(width: sign * event.scrollingDeltaX, height: sign * event.scrollingDeltaY)
            gate.move(by: delta, at: event.timestamp)
        }
        switch gate.axis {
        case .sideways:
            held = []
            if event.phase == .ended || event.phase == .cancelled {
                let gate = gate, isCancelled = event.phase == .cancelled
                onEnd { !isCancelled && gate.switches(over: $0, at: event.timestamp) }
            } else if !event.phase.isEmpty {
                onMove(&gate)
            }
            return true
        case .undecided where event.phase != .ended && event.phase != .cancelled && !event.phase.isEmpty:
            held.append(event)
            return true
        case .undecided, .vertical:
            if wasUndecided { release() }
            return false
        }
    }

    /// Sent straight to the window, past this monitor.
    private func release() {
        let events = held
        held = []
        for event in events { event.window?.sendEvent(event) }
    }
}
