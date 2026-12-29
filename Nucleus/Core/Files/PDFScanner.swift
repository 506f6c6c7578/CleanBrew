import Foundation

struct PDFReference: Hashable {
    let number: Int
    let generation: Int
}

struct PDFNode {
    enum Value {
        case scalar
        case integer(Int)
        case name(String)
        case string
        case reference(PDFReference)
        case array([PDFNode])
        case dictionary([PDFEntry])
    }

    let value: Value
    let range: Range<Int>

    var integer: Int? { if case let .integer(value) = value { value } else { nil } }
    var name: String? { if case let .name(value) = value { value } else { nil } }
    var reference: PDFReference? { if case let .reference(value) = value { value } else { nil } }
    var elements: [PDFNode]? { if case let .array(value) = value { value } else { nil } }
    var entries: [PDFEntry]? { if case let .dictionary(value) = value { value } else { nil } }
    var isString: Bool { if case .string = value { true } else { false } }

    subscript(key: String) -> PDFNode? { entries?.last { $0.key == key }?.node }
}

struct PDFEntry {
    let key: String
    let node: PDFNode
    let range: Range<Int>
}

struct PDFScanner {
    private static let maximumDepth = 100
    static let maximumNumber = 8_388_607
    private static let delimiters = Set("()<>[]{}/%".utf8)
    private static let numberStart = Set("0123456789+-.".utf8)
    private static let keywords: Set<String> = ["true", "false", "null"]

    let bytes: Data
    var position: Int

    init(_ bytes: Data, at position: Int = 0) throws {
        guard bytes.startIndex == 0, bytes.indices.contains(position) else { throw MetadataError.unsupportedDocument }
        self.bytes = bytes
        self.position = position
    }

    var isAtEnd: Bool { position >= bytes.count }

    mutating func skipSpace() {
        while position < bytes.count {
            if bytes[position] == UInt8(ascii: "%") {
                while position < bytes.count, bytes[position] != 0x0A, bytes[position] != 0x0D { position += 1 }
            } else if Self.isSpace(bytes[position]) {
                position += 1
            } else {
                return
            }
        }
    }

    mutating func take(_ keyword: String) -> Bool {
        let end = position + keyword.utf8.count
        guard end <= bytes.count, bytes[position ..< end].elementsEqual(keyword.utf8) else { return false }
        position = end
        return true
    }

    mutating func skipLineEnd() {
        if !take("\r\n"), !take("\n") { _ = take("\r") }
    }

    mutating func integer() throws -> Int {
        skipSpace()
        guard let value = Int(token()), value >= 0 else { throw MetadataError.unsupportedDocument }
        return value
    }

    mutating func objectHeader() throws -> PDFReference {
        let reference = PDFReference(number: try integer(), generation: try integer())
        skipSpace()
        guard take("obj") else { throw MetadataError.unsupportedDocument }
        return reference
    }

    mutating func node(depth: Int = 0) throws -> PDFNode {
        guard depth < Self.maximumDepth else { throw MetadataError.unsupportedDocument }
        skipSpace()
        guard !isAtEnd else { throw MetadataError.unsupportedDocument }
        let start = position
        let value = try value(depth: depth)
        return PDFNode(value: value, range: start ..< position)
    }

    private mutating func value(depth: Int) throws -> PDFNode.Value {
        switch bytes[position] {
        case UInt8(ascii: "/"): return .name(try name())
        case UInt8(ascii: "("):
            try skipLiteralString()
            return .string
        case UInt8(ascii: "["): return .array(try elements(depth: depth))
        case UInt8(ascii: "<"):
            if take("<<") { return .dictionary(try entries(depth: depth)) }
            try skipHexadecimalString()
            return .string
        default: return try number()
        }
    }

    private mutating func elements(depth: Int) throws -> [PDFNode] {
        position += 1
        var elements: [PDFNode] = []
        while true {
            skipSpace()
            if take("]") { return elements }
            elements.append(try node(depth: depth + 1))
        }
    }

    private mutating func entries(depth: Int) throws -> [PDFEntry] {
        var entries: [PDFEntry] = []
        while true {
            skipSpace()
            if take(">>") { return entries }
            let start = position
            let key = try name()
            let node = try node(depth: depth + 1)
            entries.append(PDFEntry(key: key, node: node, range: start ..< position))
        }
    }

    private mutating func name() throws -> String {
        guard take("/") else { throw MetadataError.unsupportedDocument }
        let raw = Array(token().utf8)
        guard raw.contains(UInt8(ascii: "#")) else { return String(decoding: raw, as: UTF8.self) }
        var decoded: [UInt8] = []
        var index = 0
        while index < raw.count {
            if raw[index] == UInt8(ascii: "#"), index + 2 < raw.count, let byte = UInt8(String(decoding: raw[index + 1 ... index + 2], as: UTF8.self), radix: 16) {
                decoded.append(byte)
                index += 3
            } else {
                decoded.append(raw[index])
                index += 1
            }
        }
        return String(decoding: decoded, as: UTF8.self)
    }

    private mutating func number() throws -> PDFNode.Value {
        let isNumber = Self.numberStart.contains(bytes[position])
        let text = token()
        guard isNumber || Self.keywords.contains(text) else { throw MetadataError.unsupportedDocument }
        guard let integer = Int(text) else { return .scalar }
        guard integer >= 0, let reference = try reference(to: integer) else { return .integer(integer) }
        return .reference(reference)
    }

    private mutating func reference(to number: Int) throws -> PDFReference? {
        var lookahead = self
        lookahead.skipSpace()
        guard let generation = Int(lookahead.token()), generation >= 0 else { return nil }
        lookahead.skipSpace()
        guard lookahead.token() == "R" else { return nil }
        guard number <= Self.maximumNumber else { throw MetadataError.unsupportedDocument }
        position = lookahead.position
        return PDFReference(number: number, generation: generation)
    }

    private mutating func token() -> String {
        let start = position
        while position < bytes.count, !Self.isSpace(bytes[position]), !Self.delimiters.contains(bytes[position]) { position += 1 }
        return String(decoding: bytes[start ..< position], as: UTF8.self)
    }

    private mutating func skipLiteralString() throws {
        var depth = 0
        while position < bytes.count {
            switch bytes[position] {
            case UInt8(ascii: "\\"): position += 1
            case UInt8(ascii: "("): depth += 1
            case UInt8(ascii: ")"): depth -= 1
            default: break
            }
            position += 1
            if depth == 0 { return }
        }
        throw MetadataError.unsupportedDocument
    }

    private mutating func skipHexadecimalString() throws {
        guard let end = bytes[position...].firstIndex(of: UInt8(ascii: ">")) else { throw MetadataError.unsupportedDocument }
        position = end + 1
    }

    private static func isSpace(_ byte: UInt8) -> Bool {
        byte == 0x20 || byte == 0x0A || byte == 0x0D || byte == 0x09 || byte == 0x0C || byte == 0x00
    }
}
