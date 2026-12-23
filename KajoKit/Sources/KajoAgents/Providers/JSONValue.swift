import Foundation

/// Provider JSON that Kajo holds without interpreting.
///
/// A tool's input is whatever that tool takes, so no fixed Swift type can model
/// it. It is kept as structure rather than as raw bytes because comparing two
/// tool inputs is how a permission request gets matched to the tool call it
/// belongs to, and comparing structure cannot be broken by key order the way
/// comparing bytes can.
public enum JSONValue: Hashable, Sendable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])
}

extension JSONValue {
    /// The string behind a value, when it is one. Provider text reaches the UI
    /// through accessors like this, and it stays untrusted display data.
    public var stringValue: String? {
        if case .string(let value) = self { return value }
        return nil
    }

    public var numberValue: Double? {
        if case .number(let value) = self { return value }
        return nil
    }

    public subscript(key: String) -> JSONValue? {
        if case .object(let fields) = self { return fields[key] }
        return nil
    }

    /// Cuts every text inside to a length.
    func shortened(toLength length: Int) -> JSONValue {
        switch self {
        case .string(let value): .string(String(value.prefix(length)))
        case .array(let values): .array(values.map { $0.shortened(toLength: length) })
        case .object(let fields): .object(fields.mapValues { $0.shortened(toLength: length) })
        case .null, .bool, .number: self
        }
    }
}

extension JSONValue: Codable {
    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()

        // Order matters: `true` has to come back as a bool, never as the
        // number 1, so the narrower types are tried first.
        if container.decodeNil() {
            self = .null
        } else if let value = try? container.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? container.decode(Double.self) {
            self = .number(value)
        } else if let value = try? container.decode(String.self) {
            self = .string(value)
        } else if let value = try? container.decode([JSONValue].self) {
            self = .array(value)
        } else if let value = try? container.decode([String: JSONValue].self) {
            self = .object(value)
        } else {
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "value is not JSON"
            )
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .null: try container.encodeNil()
        case .bool(let value): try container.encode(value)
        case .number(let value): try container.encode(value)
        case .string(let value): try container.encode(value)
        case .array(let value): try container.encode(value)
        case .object(let value): try container.encode(value)
        }
    }
}
