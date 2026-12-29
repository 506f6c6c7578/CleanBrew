import Foundation

package enum JSONField: Encodable, Hashable, Sendable {
    case text(String)
    case integer(Int64)
    case number(Double)
    case boolean(Bool)
    case list([JSONField])
    case object([String: JSONField])
    case null

    package init(_ value: String?) { self = value.map(Self.text) ?? .null }
    package init(_ value: Int64?) { self = value.map(Self.integer) ?? .null }
    package init(_ value: Int) { self = .integer(Int64(value)) }
    package init(_ value: Double?) { self = value.map(Self.number) ?? .null }
    package init(_ value: Bool) { self = .boolean(value) }
    package init(_ value: Date?) { self = value.map { .text($0.formatted(.iso8601)) } ?? .null }
    package init(_ values: [String]) { self = .list(values.map(Self.text)) }

    package func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case let .text(value): try container.encode(value)
        case let .integer(value): try container.encode(value)
        case let .number(value): try container.encode(value)
        case let .boolean(value): try container.encode(value)
        case let .list(values): try container.encode(values)
        case let .object(values): try container.encode(values)
        case .null: try container.encodeNil()
        }
    }

    package func document() throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return String(decoding: try encoder.encode(self), as: UTF8.self)
    }
}

extension ReviewFinding {
    package var json: JSONField {
        .object([
            "subject": .text(subject.key), "severity": .text("\(severity)"), "title": .text(title), "detail": .text(detail),
            "items": JSONField(items.map(\.name)),
        ])
    }
}

extension LogRecord {
    package func json(layout: FileSystemLayout = .system) -> JSONField {
        func masked(_ text: String?) -> JSONField { JSONField(text.map { LogRedactor.maskingHome(in: $0, layout: layout) }) }
        return .object([
            "date": JSONField(date), "source": .text(source.rawValue), "category": .text(category.rawValue), "subject": masked(subject),
            "status": .text(status.rawValue), "isSimulation": .boolean(isSimulation),
            "entries": .list(entries.map {
                .object(["date": JSONField($0.date), "kind": .text($0.line.kind.rawValue), "text": masked($0.line.text), "reason": masked($0.line.reason)])
            }),
        ])
    }
}

extension DNSReply {
    package var json: JSONField {
        .object([
            "status": .text("\(status)"), "addresses": JSONField(addresses), "durationMilliseconds": JSONField(duration.map { $0 / .milliseconds(1) }),
        ])
    }
}
