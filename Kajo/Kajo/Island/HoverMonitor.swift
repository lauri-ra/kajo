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
    private var sampling = PointerSampling()
    private var areScreensAsleep = false
    private var regions: [CGRect] = []
    private var body: CGRect?
    private var sensor: CGRect = .zero
    private var peek: CGRect = .zero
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
        let workspace = NSWorkspace.shared.notificationCenter
        workspace.addObserver(self, selector: #selector(screensDidSleep), name: NSWorkspace.screensDidSleepNotification, object: nil)
        workspace.addObserver(self, selector: #selector(screensDidWake), name: NSWorkspace.screensDidWakeNotification, object: nil)
        sample()
    }

    func updateRegions(_ regions: [CGRect], body: CGRect?, sensor: CGRect = .zero,
                       peek: CGRect = .zero, usesEdgeRecovery: Bool) {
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
        self.peek = peek
        // Taken up by the next sample, since the controller is still laying out the
        // island. A pointer already resting where the island appears needs one.
        if self.isPointerInside, sampler == nil { DispatchQueue.main.async { [weak self] in self?.sample() } }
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
        updateSamplingInterval()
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
        sampling.pointerSeen(at: point, now: .now)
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
                            pointerOnPeek: HoverRegion.contains(point, in: peek),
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
        let point = NSEvent.mouseLocation
        lazy var screen = NSScreen.screens.first { NSMouseInRect(point, $0.frame, false) }
        let interval = areScreensAsleep ? nil : sampling.interval(
            isDeciding: gate.wantsSampling || edgeGate.wantsSampling,
            isBusy: isPressing || waitingForEntry || suppressedUntilLeave || wasOverBody || stage != .hidden,
            screen: screen?.frame, visible: screen?.visibleFrame, now: .now)
        guard samplingInterval != interval else { return }
        sampler?.invalidate()
        sampler = nil
        samplingInterval = interval
        guard let interval else { return }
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

    @objc private func screensDidSleep() {
        areScreensAsleep = true
        updateSamplingInterval()
    }

    @objc private func screensDidWake() {
        areScreensAsleep = false
        updateSamplingInterval()
    }
}
