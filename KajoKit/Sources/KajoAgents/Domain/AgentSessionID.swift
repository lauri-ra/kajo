import Foundation

/// Identifies one agent session. Providers hand out session strings without
/// coordinating, so a provider's identifier is unique only within that provider
/// — pairing the two is what makes it unique across everything Kajo watches.
public struct AgentSessionID: Hashable, Codable, Sendable {
    public let provider: AgentProvider

    /// The provider's own identifier, passed through untouched so later events
    /// from that provider can be matched against it.
    public let providerSessionID: String

    public init(provider: AgentProvider, providerSessionID: String) {
        self.provider = provider
        self.providerSessionID = providerSessionID
    }

    /// A shortened form for display. Provider identifiers are long random
    /// strings, and the leading characters are enough to tell two sessions apart
    /// without pushing everything else off a narrow row.
    public var shortID: String {
        String(providerSessionID.prefix(8))
    }
}
