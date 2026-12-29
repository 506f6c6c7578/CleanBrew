import Foundation

struct PDFWriter {
    private enum Location {
        case offset(Int, generation: Int)
        case compressed(container: Int, index: Int)
    }

    private struct Group {
        var numbers: [Int] = []
        var offsets: [Int] = []
        var contents = Data()
    }

    private static let groupSize = 200
    private static let bufferSize = 1_048_576
    private static let minimumVersion = "1.5"
    private static let fieldWidths = [1, 5, 2]

    private let handle: FileHandle
    private var buffer = Data()
    private var writtenCount = 0
    private var locations: [Int: Location] = [:]
    private var group = Group()
    private var groups: [(numbers: [Int], first: Int, contents: Data)] = []

    init(url: URL, version: String) throws {
        guard FileManager.default.createFile(atPath: url.path, contents: nil) else { throw MetadataError.notCleaned }
        handle = try FileHandle(forWritingTo: url)
        try write("%PDF-\(max(version, Self.minimumVersion))\n%")
        try write(Data([0xE2, 0xE3, 0xCF, 0xD3, 0x0A]))
    }

    mutating func add(_ reference: PDFReference, contents: Data, stream: Data?) throws {
        guard stream == nil, reference.generation == 0 else { return try write(reference, contents, stream) }
        group.numbers.append(reference.number)
        group.offsets.append(group.contents.count)
        group.contents.append(contents)
        group.contents.append(0x0A)
        if group.numbers.count == Self.groupSize { try closeGroup() }
    }

    mutating func finish(root: PDFReference, highestNumber: Int) throws {
        try closeGroup()
        var number = highestNumber
        for group in groups {
            number += 1
            for (index, member) in group.numbers.enumerated() { locations[member] = .compressed(container: number, index: index) }
            let dictionary = "<</Type/ObjStm/N \(group.numbers.count)/First \(group.first)/Filter/FlateDecode/Length \(group.contents.count)>>"
            try write(PDFReference(number: number, generation: 0), Data(dictionary.utf8), group.contents)
        }
        try writeTable(as: number + 1, root: root)
        try flush()
        try handle.close()
    }

    private mutating func closeGroup() throws {
        guard !group.numbers.isEmpty else { return }
        let index = Data(zip(group.numbers, group.offsets).map { "\($0) \($1)" }.joined(separator: " ").utf8) + [0x0A]
        groups.append((group.numbers, index.count, try ZlibStream.compress(index + group.contents)))
        group = Group()
    }

    private mutating func writeTable(as number: Int, root: PDFReference) throws {
        let start = writtenCount
        locations[number] = .offset(start, generation: 0)
        var rows = Self.row(0, 0, 65_535)
        var sections = [0, 1]
        for member in locations.keys.sorted() {
            switch locations[member] {
            case let .offset(offset, generation): rows.append(Self.row(1, offset, generation))
            case let .compressed(container, index): rows.append(Self.row(2, container, index))
            case nil: continue
            }
            if sections[sections.count - 2] + sections[sections.count - 1] == member {
                sections[sections.count - 1] += 1
            } else {
                sections += [member, 1]
            }
        }
        let table = try ZlibStream.compress(rows)
        let identifier = UUID().uuidString.replacing("-", with: "")
        let dictionary = "<</Type/XRef/Size \(number + 1)/Root \(root.number) \(root.generation) R/ID[<\(identifier)><\(identifier)>]"
            + "/W\(Self.list(Self.fieldWidths))/Index\(Self.list(sections))/Filter/FlateDecode/Length \(table.count)>>"
        try write(PDFReference(number: number, generation: 0), Data(dictionary.utf8), table)
        try write("startxref\n\(start)\n%%EOF\n")
    }

    private static func row(_ values: Int...) -> Data {
        Data(zip(values, fieldWidths).flatMap { value, width in (0 ..< width).reversed().map { UInt8(truncatingIfNeeded: value >> ($0 * 8)) } })
    }

    private static func list(_ values: [Int]) -> String { "[" + values.map(String.init).joined(separator: " ") + "]" }

    private mutating func write(_ reference: PDFReference, _ contents: Data, _ stream: Data?) throws {
        locations[reference.number] = .offset(writtenCount, generation: reference.generation)
        try write("\(reference.number) \(reference.generation) obj\n")
        try write(contents)
        if let stream {
            try write("\nstream\n")
            try write(stream)
            try write("\nendstream")
        }
        try write("\nendobj\n")
    }

    private mutating func write(_ text: String) throws { try write(Data(text.utf8)) }

    private mutating func write(_ data: Data) throws {
        buffer.append(data)
        writtenCount += data.count
        if buffer.count >= Self.bufferSize { try flush() }
    }

    private mutating func flush() throws {
        try handle.write(contentsOf: buffer)
        buffer.removeAll(keepingCapacity: true)
    }
}
