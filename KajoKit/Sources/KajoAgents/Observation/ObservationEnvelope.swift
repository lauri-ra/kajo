import Foundation

/// The observation wire format. Provider interpretation belongs to ingest, not
/// the transport or reducer. Payloads are held in memory only.
public struct ObservationEnvelope: Codable, Equatable, Sendable {
    public static let currentVersion = 1
    public static let maximumMessageBytes = 64 * 1024

    public let protocolVersion: Int
    public let provider: AgentProvider
    public let payload: JSONValue

    /// Where the session runs, which no hook payload says.
    public let locator: SessionLocator?

    public init(provider: AgentProvider, payload: JSONValue, locator: SessionLocator? = nil) {
        protocolVersion = Self.currentVersion
        self.provider = provider
        self.payload = payload
        self.locator = locator
    }

    /// Unknown fields are ignored; unsupported versions and providers are
    /// rejected for this message only. A hook payload must be a JSON object.
    public static func decode(_ data: Data) throws -> Self {
        guard !data.isEmpty, data.count <= maximumMessageBytes else {
            throw ValidationError.invalidSize
        }
        return try JSONDecoder().decode(Self.self, from: data)
    }

    public func encoded() throws -> Data {
        guard case .object = payload else { throw ValidationError.invalidPayload }
        let data = try JSONEncoder().encode(self)
        guard data.count <= Self.maximumMessageBytes else {
            throw ValidationError.invalidSize
        }
        return data
    }

    /// The same message with its long texts cut, for one over the size limit. Agents
    /// send whole files along, while Kajo shows one short line of any of them.
    public func shortened() -> Self {
        guard case .object(var fields) = payload else { return self }
        // What a tool answered is never read.
        fields["tool_response"] = nil
        return Self(provider: provider, payload: JSONValue.object(fields).shortened(toLength: 1_000), locator: locator)
    }

    public init(from decoder: any Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        protocolVersion = try fields.decode(Int.self, forKey: .protocolVersion)
        guard protocolVersion == Self.currentVersion else {
            throw ValidationError.unsupportedVersion
        }
        provider = try fields.decode(AgentProvider.self, forKey: .provider)
        payload = try fields.decode(JSONValue.self, forKey: .payload)
        guard case .object = payload else { throw ValidationError.invalidPayload }
        // Only a convenience, so a malformed one must not lose the observation.
        locator = try? fields.decode(SessionLocator.self, forKey: .locator)
    }

    public enum ValidationError: Error {
        case invalidSize
        case unsupportedVersion
        case invalidPayload
    }
}
