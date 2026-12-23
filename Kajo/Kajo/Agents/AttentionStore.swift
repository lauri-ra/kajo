import Foundation
import KajoAgents
import Observation

/// The one piece of mutable state in the app: what Kajo currently believes about
/// every agent, and what the island should therefore say.
///
/// Everything that decides anything lives in KajoAgents as a pure function, so this
/// type only does the three things a pure function cannot — hold the state
/// between events, supply the clock, and tell the interface something changed.
@Observable
final class AttentionStore {

    /// Default queue summary for the simulator. Automatic delivery applies the
    /// user's notification preferences independently of this blocked-first view.
    private(set) var collapsed: CollapsedState = .idle

    /// The sections of the expanded island. Published alongside `collapsed`
    /// rather than derived on demand, because the card's height depends on how
    /// many rows there are, and the window has to be re-framed before it is drawn.
    private(set) var buckets: [AttentionBucket] = []

    private var state = AgentState()

    private(set) var notifications = NotificationSnapshot(state: AgentState(), now: .now)
    /// Delivered synchronously after reduction so bursts cannot be lost through
    /// SwiftUI observation coalescing. Refreshes carry no arrival identities.
    var onChange: ((NotificationSnapshot, Set<String>, Date) -> Void)?

    func locator(for id: AgentSessionID) -> SessionLocator? { state.session(id)?.locator }

    var blockedCount: Int {
        buckets.reduce(0) { count, bucket in
            switch bucket {
            case .needsYou(let rows), .problems(let rows): count + rows.count
            case .background: count
            }
        }
    }

    private var expiryTicker: Task<Void, Never>?

    /// How often the island is re-derived with nothing having happened.
    ///
    /// An unanswered request expires ten minutes after it was raised, and no
    /// event arrives to say so — a declined approval sends nothing at all. So
    /// without a clock the island would keep showing a request the agent gave up
    /// on. Five seconds is short enough that nobody notices the delay and long
    /// enough to leave the CPU alone. The same clock lets older completions
    /// yield the collapsed island.
    private static let tickInterval: Duration = .seconds(5)

    /// Starts the clock. Separate from `init` because a running timer belongs to
    /// a launched app, not to the act of making the object.
    func start() {
        guard expiryTicker == nil else { return }

        // The weak capture is what ends the loop: nothing cancels this task,
        // because the store lives as long as the app does, and a loop that keeps
        // ticking after its store has gone would be a leak with no owner to
        // notice it.
        expiryTicker = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: Self.tickInterval)
                guard let self else { return }
                refresh()
            }
        }
    }

    func apply(_ event: AgentEvent) {
        apply([event])
    }

    /// One observation can produce several events, such as resolving an approval
    /// and completing the turn. Reducing them together refreshes the island once.
    func apply(_ events: [AgentEvent]) {
        guard !events.isEmpty else { return }
        let now = Date.now
        let previous = notifications
        state = EventReducer.reduce(events, into: state, now: now)
        refresh(now: now, previous: previous)
    }

    /// Forgets everything. Only the simulator uses this; real sessions end by
    /// sending an event.
    func reset() {
        state = AgentState()
        refresh()
    }

    /// Recomputes the island from the state and the current time.
    ///
    /// The equality check is load-bearing rather than an optimisation: observation
    /// fires on assignment without comparing, so writing the same value every five
    /// seconds would restart animations and re-frame the panel forever.
    private func refresh(now: Date = .now, previous: NotificationSnapshot? = nil) {
        // One clock for both, so the collapsed island and the expanded list can
        // never disagree about whether something has just expired.
        let nextCollapsed = PriorityResolver.collapsed(
            items: state.items,
            sessions: state.sessions,
            now: now
        )
        if nextCollapsed != collapsed { collapsed = nextCollapsed }

        let nextBuckets = PriorityResolver.buckets(
            items: state.items,
            sessions: state.sessions,
            now: now
        )
        if nextBuckets != buckets { buckets = nextBuckets }
        notifications = NotificationSnapshot(state: state, now: now)
        onChange?(notifications, previous.map { notifications.arrivals(since: $0) } ?? [], now)
    }
}
