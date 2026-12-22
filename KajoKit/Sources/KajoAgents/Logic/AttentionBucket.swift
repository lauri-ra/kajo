import Foundation

/// An attention item paired with its project name.
///
/// Items carry only a session id, so the name is a lookup across two
/// collections. Resolving it here means it is always present, including for
/// items whose session has already been evicted.
public struct AttentionRow: Identifiable, Sendable, Equatable {
    public let item: AttentionItem
    public let projectName: String

    /// Borrowed from the item so rows keep identity across recomputation.
    public var id: String { item.id }

    public init(item: AttentionItem, projectName: String) {
        self.item = item
        self.projectName = projectName
    }
}

/// One section of the expanded island.
///
/// Each case carries only what it can hold, so a background section full of
/// approvals is not constructible. A single struct with one array per kind
/// would allow it.
public enum AttentionBucket: Identifiable, Sendable, Equatable {
    /// Approvals and input requests — someone is blocked on a human.
    case needsYou([AttentionRow])

    /// Something went wrong, or looks like it did.
    case problems([AttentionRow])

    /// Finished work nobody has looked at yet.
    case readyForReview([AttentionRow])

    /// Live sessions that need nothing. Ambient context, not a queue.
    case background([AgentSession])

    /// The section, without its contents, so ordering and list identity can name
    /// one without unpacking it.
    public enum Kind: String, Sendable, CaseIterable {
        case needsYou
        case problems
        case readyForReview
        case background
    }

    public var kind: Kind {
        switch self {
        case .needsYou: .needsYou
        case .problems: .problems
        case .readyForReview: .readyForReview
        case .background: .background
        }
    }

    /// Identity is the section, not the contents, so a list animates rows
    /// instead of replacing the whole section on every change.
    public var id: Kind { kind }

    /// The attention rows here, or nothing for `background`. Lets one piece of
    /// view code draw all three attention sections.
    public var attentionRows: [AttentionRow] {
        switch self {
        case let .needsYou(rows), let .problems(rows), let .readyForReview(rows):
            rows
        case .background:
            []
        }
    }

    /// The sessions here, or nothing for the attention sections.
    public var sessions: [AgentSession] {
        switch self {
        case .background(let sessions): sessions
        case .needsYou, .problems, .readyForReview: []
        }
    }
}
