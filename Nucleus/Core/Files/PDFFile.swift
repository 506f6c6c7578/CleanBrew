import Foundation

struct PDFObject {
    let reference: PDFReference
    let source: Data
    let node: PDFNode
    let stream: Range<Int>?

    var contents: Data? { stream.map { source[$0] } }
}

final class PDFFile {
    private enum Location: Equatable {
        case free
        case offset(Int)
        case compressed(container: Int)
    }

    private struct ObjectStream {
        let bytes: Data
        let offsets: [Int: Int]
    }

    private static let signature = Data("%PDF-".utf8)
    private static let headerLength = 1024
    private static let trailerLength = 2048
    private static let decodedLimit = 256 * 1_048_576

    let root: PDFReference
    let information: PDFNode?
    let version: String
    let highestNumber: Int
    let hasPreviousVersions: Bool

    private let bytes: Data
    private let table: [Int: Location]
    private var objectStreams: [Int: ObjectStream] = [:]
    private var remainingBytes: Int

    init(contents: Data) throws {
        guard let header = contents.prefix(Self.headerLength).range(of: Self.signature) else { throw MetadataError.unsupportedDocument }
        bytes = header.lowerBound == 0 ? contents : Data(contents[header.lowerBound...])
        version = String(decoding: bytes[Self.signature.count...].prefix(3), as: UTF8.self)
        guard version.wholeMatch(of: /[12]\.[0-9]/) != nil else { throw MetadataError.unsupportedDocument }
        var reader = CrossReferenceReader(bytes: bytes, remainingBytes: Self.decodedLimit)
        try reader.read(from: Self.lastSection(in: bytes))
        guard let root = reader.root else { throw MetadataError.unsupportedDocument }
        self.root = root
        information = reader.information
        table = reader.table
        remainingBytes = reader.remainingBytes
        highestNumber = reader.table.keys.max() ?? 0
        hasPreviousVersions = reader.hasPreviousVersions
    }

    func object(_ reference: PDFReference) throws -> PDFObject? {
        switch table[reference.number] {
        case .free, nil: return nil
        case let .offset(offset):
            let (header, node, stream) = try Self.object(at: offset, in: bytes) { try length($0) }
            guard header.number == reference.number else { throw MetadataError.unsupportedDocument }
            return PDFObject(reference: header, source: bytes, node: node, stream: stream)
        case let .compressed(container):
            let objects = try objectStream(container)
            guard let offset = objects.offsets[reference.number] else { throw MetadataError.unsupportedDocument }
            var scanner = try PDFScanner(objects.bytes, at: offset)
            return PDFObject(
                reference: PDFReference(number: reference.number, generation: 0), source: objects.bytes, node: try scanner.node(), stream: nil
            )
        }
    }

    func resolve(_ node: PDFNode) throws -> PDFNode? {
        guard let reference = node.reference else { return node }
        return try object(reference)?.node
    }

    func decode(_ object: PDFObject) throws -> Data {
        guard let contents = object.contents else { throw MetadataError.unsupportedDocument }
        let filters = try filters(of: object)
        guard !filters.isEmpty else { return contents }
        guard filters == ["FlateDecode"], object.node["DecodeParms"] == nil else { throw MetadataError.unsupportedDocument }
        return try decompress(contents)
    }

    func filters(of object: PDFObject) throws -> [String] {
        guard let filter = try object.node["Filter"].flatMap(resolve) else { return [] }
        if let name = filter.name { return [name] }
        return try filter.elements?.compactMap { try resolve($0)?.name } ?? []
    }

    private func length(_ node: PDFNode, isContainer: Bool = false) throws -> Int {
        if let length = node.integer { return length }
        guard let reference = node.reference else { throw MetadataError.unsupportedDocument }
        switch table[reference.number] {
        case let .offset(offset):
            var scanner = try PDFScanner(bytes, at: offset)
            guard try scanner.objectHeader().number == reference.number else { throw MetadataError.unsupportedDocument }
            return try scanner.integer()
        case let .compressed(container) where !isContainer:
            let objects = try objectStream(container)
            guard let offset = objects.offsets[reference.number] else { throw MetadataError.unsupportedDocument }
            var scanner = try PDFScanner(objects.bytes, at: offset)
            return try scanner.integer()
        case .compressed, .free, nil: throw MetadataError.unsupportedDocument
        }
    }

    private func objectStream(_ number: Int) throws -> ObjectStream {
        if let known = objectStreams[number] { return known }
        guard case let .offset(offset) = table[number] else { throw MetadataError.unsupportedDocument }
        let (header, node, stream) = try Self.object(at: offset, in: bytes) { try length($0, isContainer: true) }
        let container = PDFObject(reference: header, source: bytes, node: node, stream: stream)
        guard header.number == number, node["Type"]?.name == "ObjStm", let count = node["N"]?.integer, let first = node["First"]?.integer else {
            throw MetadataError.unsupportedDocument
        }
        let decoded = Data(try decode(container))
        guard count <= decoded.count, first <= decoded.count else { throw MetadataError.unsupportedDocument }
        var offsets: [Int: Int] = [:]
        if count > 0 {
            var scanner = try PDFScanner(decoded)
            for _ in 0 ..< count { offsets[try scanner.integer()] = first + min(try scanner.integer(), decoded.count) }
        }
        let objects = ObjectStream(bytes: decoded, offsets: offsets)
        objectStreams[number] = objects
        return objects
    }

    private func decompress(_ data: Data) throws -> Data {
        let result = try ZlibStream.decompress(data, limit: remainingBytes)
        remainingBytes -= result.count
        return result
    }

    fileprivate static func object(
        at offset: Int, in bytes: Data, length: (PDFNode) throws -> Int
    ) throws -> (reference: PDFReference, node: PDFNode, stream: Range<Int>?) {
        var scanner = try PDFScanner(bytes, at: offset)
        let reference = try scanner.objectHeader()
        let node = try scanner.node()
        guard node.entries != nil else { return (reference, node, nil) }
        scanner.skipSpace()
        guard scanner.take("stream") else { return (reference, node, nil) }
        scanner.skipLineEnd()
        let start = scanner.position
        guard let count = try node["Length"].map(length), count >= 0, count <= bytes.count - start else { throw MetadataError.unsupportedDocument }
        scanner.position = start + count
        while !scanner.isAtEnd, [0x0A, 0x0D, 0x20].contains(bytes[scanner.position]) { scanner.position += 1 }
        guard scanner.take("endstream") else { throw MetadataError.unsupportedDocument }
        return (reference, node, start ..< start + count)
    }

    private static func lastSection(in bytes: Data) throws -> Int {
        guard let keyword = bytes.suffix(trailerLength).range(of: Data("startxref".utf8), options: .backwards) else {
            throw MetadataError.unsupportedDocument
        }
        var scanner = try PDFScanner(bytes, at: keyword.upperBound)
        return try scanner.integer()
    }
}

extension PDFFile {
    private struct CrossReferenceReader {
        private static let maximumWidth = 8

        let bytes: Data
        var remainingBytes: Int
        private(set) var table: [Int: Location] = [:]
        private(set) var root: PDFReference?
        private(set) var information: PDFNode?
        private(set) var hasPreviousVersions = false

        init(bytes: Data, remainingBytes: Int) {
            self.bytes = bytes
            self.remainingBytes = remainingBytes
        }

        mutating func read(from start: Int) throws {
            var next: Int? = start
            var visited: Set<Int> = []
            while let offset = next {
                guard visited.insert(offset).inserted else { throw MetadataError.unsupportedDocument }
                var scanner = try PDFScanner(bytes, at: offset)
                scanner.skipSpace()
                let trailer: PDFNode
                if scanner.take("xref") {
                    let entries = try Self.entries(from: &scanner)
                    trailer = try scanner.node()
                    if let hybrid = trailer["XRefStm"]?.integer { _ = try readStream(at: hybrid) }
                    try add(entries)
                } else {
                    trailer = try readStream(at: offset)
                }
                guard trailer["Encrypt"] == nil else { throw MetadataError.encrypted }
                root = root ?? trailer["Root"]?.reference
                information = information ?? trailer["Info"]
                next = trailer["Prev"]?.integer
            }
        }

        private mutating func add(_ entries: [(number: Int, location: Location)]) throws {
            for (number, location) in entries where number > 0 {
                guard number <= PDFScanner.maximumNumber else { throw MetadataError.unsupportedDocument }
                if let current = table[number] {
                    if location != .free, location != current { hasPreviousVersions = true }
                } else {
                    table[number] = location
                }
            }
        }

        private static func entries(from scanner: inout PDFScanner) throws -> [(number: Int, location: Location)] {
            var entries: [(number: Int, location: Location)] = []
            while true {
                scanner.skipSpace()
                if scanner.take("trailer") { return entries }
                let first = try scanner.integer()
                let count = try scanner.integer()
                guard first <= PDFScanner.maximumNumber, count <= scanner.bytes.count else { throw MetadataError.unsupportedDocument }
                for index in 0 ..< count {
                    let offset = try scanner.integer()
                    _ = try scanner.integer()
                    scanner.skipSpace()
                    let isUsed = scanner.take("n")
                    guard isUsed || scanner.take("f") else { throw MetadataError.unsupportedDocument }
                    entries.append((first + index, isUsed && offset > 0 ? .offset(offset) : .free))
                }
            }
        }

        private mutating func readStream(at offset: Int) throws -> PDFNode {
            let (_, node, stream) = try PDFFile.object(at: offset, in: bytes) { node in
                guard let length = node.integer else { throw MetadataError.unsupportedDocument }
                return length
            }
            guard node["Type"]?.name == "XRef", let stream, let size = node["Size"]?.integer,
                  let widths = node["W"]?.elements?.compactMap(\.integer), widths.count == 3, widths.allSatisfy({ 0 ... Self.maximumWidth ~= $0 })
            else { throw MetadataError.unsupportedDocument }
            let sections = node["Index"]?.elements?.compactMap(\.integer) ?? [0, size]
            guard sections.count.isMultiple(of: 2), sections.allSatisfy({ 0 ... PDFScanner.maximumNumber ~= $0 }) else { throw MetadataError.unsupportedDocument }
            let rows = try rows(of: node, contents: bytes[stream])
            var position = 0
            func field(_ width: Int) -> Int {
                defer { position += width }
                return rows[position ..< position + width].reduce(0) { ($0 & 0xFF_FFFF_FFFF_FFFF) << 8 | Int($1) }
            }
            var entries: [(number: Int, location: Location)] = []
            for section in stride(from: 0, to: sections.count, by: 2) {
                for index in 0 ..< sections[section + 1] {
                    guard position + widths.reduce(0, +) <= rows.count else { throw MetadataError.unsupportedDocument }
                    let kind = widths[0] == 0 ? 1 : field(widths[0])
                    let value = field(widths[1])
                    _ = field(widths[2])
                    let location: Location = kind == 1 ? .offset(value) : kind == 2 ? .compressed(container: value) : .free
                    entries.append((sections[section] + index, location))
                }
            }
            try add(entries)
            return node
        }

        private mutating func rows(of node: PDFNode, contents: Data) throws -> Data {
            guard let filter = node["Filter"] else { return Data(contents) }
            guard (filter.name ?? filter.elements?.first?.name) == "FlateDecode", filter.elements?.count ?? 1 == 1 else {
                throw MetadataError.unsupportedDocument
            }
            let decoded = try ZlibStream.decompress(contents, limit: remainingBytes)
            remainingBytes -= decoded.count
            let parameters = node["DecodeParms"]
            guard let options = parameters?.elements?.first ?? parameters, let predictor = options["Predictor"]?.integer, predictor > 1 else { return decoded }
            guard predictor >= 10, options["Colors"]?.integer ?? 1 == 1, options["BitsPerComponent"]?.integer ?? 8 == 8,
                  let columns = options["Columns"]?.integer, 1 ... 3 * Self.maximumWidth ~= columns
            else { throw MetadataError.unsupportedDocument }
            return try Self.unpredicted(decoded, columns: columns)
        }

        private static func unpredicted(_ data: Data, columns: Int) throws -> Data {
            var result = Data(capacity: data.count)
            var previous = [UInt8](repeating: 0, count: columns)
            for start in stride(from: 0, to: data.count - columns, by: columns + 1) {
                var row = [UInt8](data[start + 1 ... start + columns])
                for index in row.indices {
                    let left = index > 0 ? Int(row[index - 1]) : 0
                    let above = Int(previous[index])
                    let corner = index > 0 ? Int(previous[index - 1]) : 0
                    let prediction = switch data[start] {
                    case 0: 0
                    case 1: left
                    case 2: above
                    case 3: (left + above) / 2
                    case 4: [left, above, corner].min { abs(left + above - corner - $0) < abs(left + above - corner - $1) } ?? 0
                    default: throw MetadataError.unsupportedDocument
                    }
                    row[index] &+= UInt8(prediction)
                }
                result.append(contentsOf: row)
                previous = row
            }
            return result
        }
    }
}
