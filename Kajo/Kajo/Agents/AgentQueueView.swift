import KajoAgents
import SwiftUI

/// The sizes the expanded island is built from.
///
/// Every row is a fixed height and every string is a single truncated line, so
/// the card's total height can be *computed* rather than measured. That matters
/// beyond tidiness: AppKit owns the window's frame, and the frame decides where
/// clicks are accepted, so a height that came back from SwiftUI after layout
/// would always be one pass behind the pixels on screen.
///
/// The numbers live beside the view rather than in `ScreenMetrics` because they
/// are typography, not screen geometry — change a font size here and these must
/// change with it.
struct AgentQueueMetrics {

    static let width: CGFloat = 380
    static let rowHeight: CGFloat = 34
    static let headerHeight: CGFloat = 16
    static let sectionSpacing: CGFloat = 6
    static let horizontalPadding: CGFloat = 12
    static let verticalPadding: CGFloat = 8

    /// Height of the one line shown when there is genuinely nothing to list.
    static let placeholderHeight: CGFloat = 22
    static let updateNoticeHeight: CGFloat = 16

    /// How far the expanded island has to reach below the housing to fit
    /// the visible rows and any new-item notice without clipping.
    static func drop(for queue: ExpandedQueue) -> CGFloat {
        let padding = verticalPadding * 2
        let notice = queue.newItemCount > 0 ? sectionSpacing + updateNoticeHeight : 0

        guard !queue.sections.isEmpty else { return padding + placeholderHeight + notice }

        let rows = queue.sections.reduce(0) { $0 + $1.rows.count }
        let gaps = CGFloat(queue.sections.count - 1) * sectionSpacing

        return padding
            + CGFloat(queue.sections.count) * headerHeight
            + CGFloat(rows) * rowHeight
            + gaps
            + notice
    }
}

/// The island once someone has looked at it: the queue, in the sections the
/// resolver supplies, with positions held for the current hover interaction.
///
/// This is the first surface allowed to show provider text — a tool's arguments,
/// an agent's own summary — so it is also the first place a line limit is
/// load-bearing rather than cosmetic.
struct AgentQueueView: View {

    let queue: ExpandedQueue
    let open: (AgentSessionID) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: AgentQueueMetrics.sectionSpacing) {
            if queue.sections.isEmpty {
                Text(queue.newItemCount > 0 ? "Queue updated" : "Nothing waiting")
                    .font(.system(size: 11))
                    .foregroundStyle(Color.white.opacity(0.45))
                    .frame(height: AgentQueueMetrics.placeholderHeight)
            } else {
                ForEach(queue.sections) { section in
                    sectionView(section)
                }
            }

            if queue.newItemCount > 0 {
                Text(queue.newItemCount == 1
                    ? "1 new item · Reopen to view"
                    : "\(queue.newItemCount) new items · Reopen to view")
                    .font(.system(size: 10))
                    .foregroundStyle(Color.white.opacity(0.55))
                    .lineLimit(1)
                    .frame(height: AgentQueueMetrics.updateNoticeHeight, alignment: .leading)
            }
        }
        .padding(.horizontal, AgentQueueMetrics.horizontalPadding)
        .padding(.vertical, AgentQueueMetrics.verticalPadding)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    @ViewBuilder
    private func sectionView(_ section: ExpandedQueue.Section) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title(for: section.kind))
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(Color.white.opacity(0.35))
                .textCase(.uppercase)
                .frame(height: AgentQueueMetrics.headerHeight, alignment: .leading)

            ForEach(section.rows) { row in
                switch row {
                case .attention(let attention):
                    rowButton(attention.item.sessionID) { AttentionRowView(row: attention) }
                case .session(let session):
                    rowButton(session.id) { BackgroundRow(session: session) }
                case .removed(_, let projectName): RemovedRow(projectName: projectName)
                }
            }
        }
    }

    private func rowButton(_ id: AgentSessionID, @ViewBuilder label: () -> some View) -> some View {
        let row = label()
        return Button { open(id) } label: { row.contentShape(.rect) }
            .buttonStyle(AgentButtonStyle())
    }

    private func title(for kind: AttentionBucket.Kind) -> String {
        switch kind {
        case .needsYou: "Needs you"
        case .problems: "Problems"
        case .background: "Background"
        }
    }
}

/// Keeps the slot without displaying an obsolete request, activity, or timer.
private struct RemovedRow: View {
    let projectName: String

    var body: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(Color.white.opacity(0.15))
                .frame(width: 5, height: 5)

            VStack(alignment: .leading, spacing: 1) {
                Text(projectName)
                    .font(.system(size: 11))
                    .lineLimit(1)
                Text("No longer in queue")
                    .font(.system(size: 10))
            }
            .foregroundStyle(Color.white.opacity(0.35))

            Spacer(minLength: 4)
        }
        .frame(height: AgentQueueMetrics.rowHeight)
    }
}

/// One thing waiting for a person.
private struct AttentionRowView: View {

    let row: AttentionRow

    var body: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(tint)
                .frame(width: 5, height: 5)

            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(row.projectName)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.95))
                        .lineLimit(1)

                    Text(kindLabel)
                        .font(.system(size: 10))
                        .foregroundStyle(Color.white.opacity(0.5))
                        .lineLimit(1)
                }

                // Provider text. Truncated in the middle because most of it is
                // paths and commands, where both ends carry the meaning.
                Text(detail)
                    .font(.system(size: 10))
                    .foregroundStyle(Color.white.opacity(0.45))
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            Spacer(minLength: 4)

            // Counts itself up without a timer, which the island would otherwise
            // need purely to keep a waiting time honest.
            Text(row.item.createdAt, style: .relative)
                .font(.system(size: 10).monospacedDigit())
                .foregroundStyle(Color.white.opacity(0.4))
                .lineLimit(1)
                .fixedSize()
        }
        .frame(height: AgentQueueMetrics.rowHeight)
    }

    private var tint: Color {
        switch (row.item.kind, row.item.confidence) {
        case (.approval, _), (.input, _): .orange
        case (.problem, .providerConfirmed): .orange
        case (.problem, .inferred): Color.white.opacity(0.4)
        case (.readyForReview, _): Color.white.opacity(0.55)
        }
    }

    private var kindLabel: String {
        switch (row.item.kind, row.item.confidence) {
        case (.approval, _): "approval"
        case (.input, _): "input"
        case (.problem, .providerConfirmed): "failed"
        case (.problem, .inferred): "may have stopped"
        case (.readyForReview, _): "finished"
        }
    }

    /// The provider's own words where it has any, and its name either way, so a
    /// row is never blank and never lies about which agent it came from.
    private var detail: String {
        let provider = row.item.sessionID.provider.displayName
        let words = row.item.summary ?? row.item.action?.displayDetail ?? row.item.title
        return provider + " · " + words
    }
}

/// One live session that needs nothing. Ambient context, not a queue.
private struct BackgroundRow: View {

    let session: AgentSession

    var body: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(Color.white.opacity(0.25))
                .frame(width: 5, height: 5)

            Text(session.project.displayName(for: session.id))
                .font(.system(size: 11))
                .foregroundStyle(Color.white.opacity(0.7))
                .lineLimit(1)

            Text(phaseLabel)
                .font(.system(size: 10))
                .foregroundStyle(Color.white.opacity(0.4))

            if let activity = session.currentActivity {
                Text(activity.label)
                    .font(.system(size: 10))
                    .foregroundStyle(Color.white.opacity(0.35))
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            Spacer(minLength: 4)

            Text(session.startedAt, style: .relative)
                .font(.system(size: 10).monospacedDigit())
                .foregroundStyle(Color.white.opacity(0.3))
                .lineLimit(1)
                .fixedSize()
        }
        .frame(height: AgentQueueMetrics.rowHeight)
    }

    /// The honest phase, in the plainest word for it. `unknown` is said out loud
    /// rather than dressed up as something more confident.
    private var phaseLabel: String {
        switch session.phase {
        case .starting: "starting"
        case .running: "working"
        case .idle: "waiting"
        case .unknown: "unknown"
        case .stale: "no response"
        case .ended: "ended"
        }
    }
}
