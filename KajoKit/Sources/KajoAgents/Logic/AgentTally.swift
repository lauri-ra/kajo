/// The agents at work, for a space with room for just one number.
public struct AgentTally: Equatable, Sendable {
    /// Working or waiting for the user. An agent that failed or went quiet is neither.
    public let count: Int

    /// Whether any of them can go no further without the user.
    public let needsYou: Bool

    public init(_ buckets: [AttentionBucket] = []) {
        var waiting: Set<AgentSessionID> = [], working: Set<AgentSessionID> = []
        for bucket in buckets {
            switch bucket {
            case .needsYou(let rows): waiting.formUnion(rows.map(\.item.sessionID))
            case .background(let sessions): working.formUnion(sessions.filter { $0.phase == .running }.map(\.id))
            case .problems: break
            }
        }
        // One agent can be in both sections, and can wait for several things at once.
        count = waiting.union(working).count
        needsYou = !waiting.isEmpty
    }
}
