import Foundation

enum JSONValue: Decodable, Sendable {
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])
    case unsupported

    init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let value = try? container.decode(String.self) {
            self = .string(value)
        } else if let value = try? container.decode([JSONValue].self) {
            self = .array(value)
        } else if let value = try? container.decode([String: JSONValue].self) {
            self = .object(value)
        } else {
            self = .unsupported
        }
    }

    subscript(key: String) -> JSONValue? {
        guard case let .object(values) = self else { return nil }
        return values[key]
    }

    var string: String? {
        guard case let .string(value) = self else { return nil }
        return value
    }

    var elements: [JSONValue] {
        guard case let .array(values) = self else { return [self] }
        return values
    }

    var strings: [String] {
        elements.compactMap(\.string)
    }
}
