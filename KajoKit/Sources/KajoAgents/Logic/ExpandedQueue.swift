/// The queue's presentation during one hover interaction.
///
/// Owned by the island controller. While expanded, section and row identities
/// stay fixed; only their contents change. New rows wait for the next opening,
/// and rows no longer supplied by the resolver leave explicit placeholders.
public struct ExpandedQueue: Sendable, Equatable {
    public struct Section: Identifiable, Sendable, Equatable {
        public let kind: AttentionBucket.Kind
        public let rows: [Row]

        public var id: AttentionBucket.Kind { kind }
    }

    public enum Row: Identifiable, Sendable, Equatable {
        case attention(AttentionRow)
        case session(AgentSession)
        case removed(id: ID, projectName: String)

        public enum ID: Hashable, Sendable {
            case attention(String)
            case session(AgentSessionID)
        }

        public var id: ID {
            switch self {
            case .attention(let row): .attention(row.id)
            case .session(let session): .session(session.id)
            case .removed(let id, _): id
            }
        }

        public var projectName: String {
            switch self {
            case .attention(let row): row.projectName
            case .session(let session): session.project.displayName(for: session.id)
            case .removed(_, let name): name
            }
        }
    }

    public private(set) var sections: [Section] = []
    public private(set) var newItemCount = 0
    public private(set) var isExpanded = false

    public init() {}

    /// Supply the resolver's latest buckets, even while collapsed. An opening
    /// adopts their current order; subsequent updates preserve every row slot.
    public mutating func update(buckets: [AttentionBucket], isExpanded: Bool) {
        let latest = buckets.map { bucket in
            Section(
                kind: bucket.kind,
                rows: bucket.attentionRows.map(Row.attention) + bucket.sessions.map(Row.session)
            )
        }

        if !isExpanded || !self.isExpanded {
            sections = latest
            newItemCount = 0
        } else {
            let rowsByID = Dictionary(
                latest.flatMap(\.rows).map { ($0.id, $0) },
                uniquingKeysWith: { first, _ in first }
            )
            let visibleIDs = Set(sections.flatMap(\.rows).map(\.id))
            newItemCount = Set(rowsByID.keys).subtracting(visibleIDs).count

            sections = sections.map { section in
                Section(kind: section.kind, rows: section.rows.map { row in
                    rowsByID[row.id] ?? .removed(id: row.id, projectName: row.projectName)
                })
            }
        }

        self.isExpanded = isExpanded
    }
}
