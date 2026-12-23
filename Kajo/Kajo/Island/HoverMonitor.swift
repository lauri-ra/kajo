import AppKit
import KajoIsland

/// Mouse observation never installs a clickable window over the recovery sensor
/// or travel corridor. Local monitors return the original event unchanged.
final class HoverMonitor {
    private var gate = HoverGate()
    private var edgeGate = EdgeHoverGate()
    private var globalMonitor: Any?
    private var localMonitor: Any?
    private var sampler: Timer?
    private var samplingInterval: TimeInterval?
    private var regions: [CGRect] = []
    private var body: CGRect?
    private var sensor: CGRect = .zero
    private var lip: CGRect = .zero
    private var usesEdgeRecovery = false
    private var waitingForEntry = false
    private var suppressedUntilLeave = false
    private var wasOverBody = false

    /// A drag that began on the island may wander off it without closing it.
    private(set) var isPressing = false
    private static let clicks: Set<NSEvent.EventType> = [.leftMouseDown, .rightMouseDown, .otherMouseDown]

    private let onChange: (EdgeHoverGate.Stage) -> Void
    private let onHover: (Bool) -> Void
    private let onOutsideClick: () -> Void

    /// Called whenever the pointer may have moved.
    var onSample: () -> Void = {}

    init(onChange: @escaping (EdgeHoverGate.Stage) -> Void, onHover: @escaping (Bool) -> Void,
         onOutsideClick: @escaping () -> Void) {
        self.onChange = onChange
        self.onHover = onHover
        self.onOutsideClick = onOutsideClick
    }

    func start() {
        let mask: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged, .rightMouseDragged,
                                         .leftMouseDown, .rightMouseDown, .otherMouseDown]
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: mask) { [weak self] event in
            MainActor.assumeIsolated {
                guard let self else { return }
                // Global monitors only see clicks meant for other apps. Someone
                // using what lies beneath the island should not have it open.
                if Self.clicks.contains(event.type), self.stage == .hidden { self.reset() }
                self.receive(event)
            }
        }
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: mask) { [weak self] event in
            MainActor.assumeIsolated { self?.receive(event) }
            return event
        }
        sample()
    }

    func updateRegions(_ regions: [CGRect], body: CGRect?, sensor: CGRect = .zero,
                       lip: CGRect = .zero, usesEdgeRecovery: Bool) {
        if self.usesEdgeRecovery != usesEdgeRecovery {
            let wasOpen = stage == .expanded
            gate.reset()
            edgeGate.reset()
            if wasOpen {
                if usesEdgeRecovery { edgeGate.openExpanded() } else { gate.open() }
            }
        }
        self.usesEdgeRecovery = usesEdgeRecovery
        self.regions = regions
        self.body = body
        self.sensor = sensor
        self.lip = lip
        // The common-mode timer samples the new geometry without re-entering
        // the controller while it is still laying out the island.
    }

    var isPointerInside: Bool {
        let point = NSEvent.mouseLocation
        return regions.contains { HoverRegion.contains(point, in: $0) }
    }

    private var isPointerOverBody: Bool {
        body.map { HoverRegion.contains(NSEvent.mouseLocation, in: $0) } == true
    }

    func openFromMenu() {
        if usesEdgeRecovery { edgeGate.openExpanded() } else { gate.open() }
        waitingForEntry = true
        suppressedUntilLeave = false
        updateSamplingInterval()
    }

    func reset() {
        gate.reset()
        edgeGate.reset()
        waitingForEntry = false
        suppressedUntilLeave = isPointerInside
        wasOverBody = false
    }

    private func receive(_ event: NSEvent) {
        if Self.clicks.contains(event.type),
           !isPointerOverBody {
            onOutsideClick()
        }
        if event.type == .leftMouseDown, isPointerOverBody { isPressing = true }
        sample()
    }

    private func sample() {
        defer { updateSamplingInterval(); onSample() }
        let point = NSEvent.mouseLocation
        if NSEvent.pressedMouseButtons & 1 == 0 { isPressing = false }
        let inside = isPressing || regions.contains { HoverRegion.contains(point, in: $0) }
        let overBody = isPointerOverBody
        if overBody != wasOverBody { wasOverBody = overBody; onHover(overBody) }
        if suppressedUntilLeave {
            if !inside { suppressedUntilLeave = false }
            return
        }
        if waitingForEntry {
            guard overBody else { return }
            waitingForEntry = false
        }
        let previous = stage
        if usesEdgeRecovery {
            edgeGate.update(pointerInSensor: HoverRegion.contains(point, in: sensor),
                            pointerOnLip: HoverRegion.contains(point, in: lip),
                            pointerInExpandedRegion: inside, now: .now)
        } else {
            gate.update(pointerIsInside: inside, now: .now)
        }
        if stage != previous { onChange(stage) }
    }

    private var stage: EdgeHoverGate.Stage {
        usesEdgeRecovery ? edgeGate.stage : (gate.isOpen ? .expanded : .hidden)
    }

    private func updateSamplingInterval() {
        // Idle polling is the fallback when mouse-moved callbacks never reach
        // Kajo over system UI. Once a dwell starts, sample at the usual cadence.
        let interval: TimeInterval = gate.wantsSampling || edgeGate.wantsSampling ? 0.03 : 0.1
        guard samplingInterval != interval else { return }
        sampler?.invalidate()
        samplingInterval = interval
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] timer in
            let isAlive = MainActor.assumeIsolated {
                guard let self else { return false }
                self.sample()
                return true
            }
            if !isAlive { timer.invalidate() }
        }
        timer.tolerance = interval / 10
        sampler = timer
        // Keep sampling while AppKit is tracking menus as well as in its
        // default run-loop mode. No tracking window or mouse capture is needed.
        RunLoop.main.add(timer, forMode: .common)
    }
}
