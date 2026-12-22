import Foundation

/// The current picture of the world: what the reducer builds and the resolver
/// consumes. Held as dictionaries because every rule the reducer enforces is a
/// lookup by identifier, and only the reducer can mutate it, so state never
/// changes except by applying an event.
public struct AgentState: Sendable, Equatable {
    private var sessionsByID: [AgentSessionID: AgentSession] = [:]
    private var itemsByID: [String: AttentionItem] = [:]

    public init() {}

    /// Unordered. Harmless only because the resolver sorts deterministically
    /// rather than trusting the order it is handed.
    public var sessions: [AgentSession] { Array(sessionsByID.values) }
    public var items: [AttentionItem] { Array(itemsByID.values) }

    public func session(_ id: AgentSessionID) -> AgentSession? { sessionsByID[id] }
    public func item(_ id: String) -> AttentionItem? { itemsByID[id] }

    mutating func put(_ session: AgentSession) { sessionsByID[session.id] = session }
    mutating func put(_ item: AttentionItem) { itemsByID[item.id] = item }
}
