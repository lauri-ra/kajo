import KajoAgents
import KajoIsland
import SwiftUI

/// Puts the agent queue on the island. The only type that knows both sides.
final class AgentActivity: IslandActivity {
    let id = ActivityID(rawValue: "agents")
    let title = "Agents"
    let symbolName = "terminal"
    let expandedWidth = AgentQueueMetrics.width
    private(set) var revision = 0

    private let store: AttentionStore
    private let settings: NotificationSettings
    private weak var island: IslandController?
    private var nominator = AgentAlertNominator()

    /// Keeps the last headline after its alert ends, for the retreat.
    private var headline: CollapsedState = .idle { didSet { if headline != oldValue { revision += 1 } } }
    private var queue = ExpandedQueue() { didSet { if queue != oldValue { revision += 1 } } }

    init(store: AttentionStore, settings: NotificationSettings) {
        self.store = store
        self.settings = settings
    }

    func start(on island: IslandController) {
        self.island = island
        store.onChange = { [weak self] _, arrivals, now in self?.refresh(arrivals: arrivals, now: now) }
        settings.onChange = { [weak self] in self?.refresh(now: .now) }
        refresh(now: .now)
    }

    func compactView(for content: IslandPresentation.Content) -> AnyView { AnyView(AgentPill(state: headline)) }

    func expandedView() -> AnyView { AnyView(AgentQueueView(queue: queue)) }

    func expandedViewDidChange(isOpen: Bool, now: Date) {
        queue.update(buckets: store.buckets, isExpanded: isOpen)
        island?.change(now: now) { $0.setExpanded(expandedContent, for: id, now: now) }
    }

    private func refresh(arrivals: Set<String> = [], now: Date) {
        queue.update(buckets: store.buckets, isExpanded: queue.isExpanded)
        island?.change(now: now) { island in
            switch nominator.update(snapshot: store.notifications, arrivals: arrivals, preferences: settings.preferences,
                                    isLive: island.hasAlert(from: id), now: now) {
            case .arrive(let alert):
                headline = alert.headline
                island.arrive(IslandAlert(alert), from: id, now: now)
            case .update(let alert):
                headline = alert.headline
                island.update(IslandAlert(alert), from: id, now: now)
            case .withdraw:
                island.withdrawAlert(from: id, now: now)
            case nil:
                break
            }
            island.setExpanded(expandedContent, for: id, now: now)
        }
    }

    private var expandedContent: ExpandedContent {
        ExpandedContent(
            size: CGSize(width: expandedWidth, height: AgentQueueMetrics.drop(for: queue)),
            hasContent: !queue.sections.isEmpty,
            expandsWhenIdle: true
        )
    }
}

private extension IslandAlert {
    init(_ alert: AgentAlert) {
        self.init(id: alert.id, urgency: alert.isUrgent ? .urgent : .passive, rank: alert.rank,
                  hold: alert.hold, expiresAt: alert.expiresAt, layout: .belowNotch(width: 280, height: 24))
    }
}
