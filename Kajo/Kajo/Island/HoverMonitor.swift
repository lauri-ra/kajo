import AppKit
import KajoKit

/// Mouse observation never installs a clickable window over the recovery sensor
/// or travel corridor. Local monitors return the original event unchanged.
final class HoverMonitor {
    private var gate = HoverGate()
    private var globalMonitor: Any?
    private var localMonitor: Any?
    private var sampler: Task<Void, Never>?
    private var regions: [CGRect] = []
    private var body: CGRect?
    private var dwell = HoverGate.dwell
    private var waitingForEntry = false
    private var suppressedUntilLeave = false
    private var wasOverBody = false
    private let onChange: (Bool) -> Void
    private let onHover: (Bool) -> Void
    private let onOutsideClick: () -> Void

    init(onChange: @escaping (Bool) -> Void, onHover: @escaping (Bool) -> Void,
         onOutsideClick: @escaping () -> Void) {
        self.onChange = onChange
        self.onHover = onHover
        self.onOutsideClick = onOutsideClick
    }

    func start() {
        let mask: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged, .rightMouseDragged,
                                         .leftMouseDown, .rightMouseDown, .otherMouseDown]
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: mask) { [weak self] event in
            MainActor.assumeIsolated { self?.receive(event) }
        }
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: mask) { [weak self] event in
            MainActor.assumeIsolated { self?.receive(event) }
            return event
        }
        sample()
    }

    func updateRegions(_ regions: [CGRect], body: CGRect?, hiddenExternal: Bool) {
        self.regions = regions
        self.body = body
        dwell = hiddenExternal ? 0.4 : HoverGate.dwell
        if regions.contains(where: { $0.contains(NSEvent.mouseLocation) }) { startSampling() }
    }

    func openFromMenu() {
        gate.open()
        waitingForEntry = true
        suppressedUntilLeave = false
        startSampling()
    }

    func reset() {
        gate.reset()
        waitingForEntry = false
        suppressedUntilLeave = true
        wasOverBody = false
    }

    private func receive(_ event: NSEvent) {
        if [.leftMouseDown, .rightMouseDown, .otherMouseDown].contains(event.type),
           body?.contains(NSEvent.mouseLocation) != true {
            onOutsideClick()
        }
        sample()
    }

    private func sample() {
        let point = NSEvent.mouseLocation
        let inside = regions.contains { $0.contains(point) }
        let overBody = body?.contains(point) == true
        if overBody != wasOverBody { wasOverBody = overBody; onHover(overBody) }
        if suppressedUntilLeave {
            if !inside { suppressedUntilLeave = false }
            return
        }
        if waitingForEntry {
            guard overBody else { return }
            waitingForEntry = false
        }
        let wasOpen = gate.isOpen
        gate.update(pointerIsInside: inside, now: .now, dwell: dwell)
        if gate.wantsSampling { startSampling() } else { sampler?.cancel(); sampler = nil }
        if gate.isOpen != wasOpen { onChange(gate.isOpen) }
    }

    private func startSampling() {
        guard sampler == nil else { return }
        sampler = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(30))
                guard !Task.isCancelled, let self else { return }
                sample()
            }
        }
    }
}
