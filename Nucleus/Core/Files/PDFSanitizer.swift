import CoreGraphics
import Foundation
import ImageIO

struct PDFSanitizer {
    private struct Edit {
        let range: Range<Int>
        var replacement = Data()
    }

    private struct Changes {
        var edits: [Edit] = []
        var references: [PDFReference] = []
        var findings: Set<MetadataReport.Finding> = []
        var contents: Data?
    }

    private struct Survey {
        var findings: Set<MetadataReport.Finding> = []
        var count = 0
        var highestNumber = 0
    }

    private static let dateKeys: Set<String> = ["CreationDate", "ModDate", "LastModified"]
    private static let applicationKeys: Set<String> = ["PieceInfo", "SpiderInfo"]

    private let file: PDFFile
    private let pageCount: Int

    init(contentsOf url: URL) throws {
        file = try PDFFile(contents: Data(contentsOf: url, options: .alwaysMapped))
        guard let document = CGPDFDocument(url as CFURL), document.numberOfPages > 0 else { throw MetadataError.unsupportedDocument }
        pageCount = document.numberOfPages
    }

    func findings() throws -> [MetadataReport.Finding] {
        let found = try survey().findings
        return MetadataReport.Finding.allCases.filter(found.contains)
    }

    func write(to url: URL) throws {
        var writer = try PDFWriter(url: url, version: file.version)
        let survey = try survey { try writer.add($0, contents: $1, stream: $2) }
        try writer.finish(root: file.root, highestNumber: survey.highestNumber)
        let result = try Self(contentsOf: url)
        let check = try result.survey()
        guard check.findings.isEmpty, check.count == survey.count, result.pageCount == pageCount else { throw MetadataError.notCleaned }
    }

    private func survey(_ body: (PDFReference, Data, Data?) throws -> Void = { _, _, _ in }) throws -> Survey {
        var survey = Survey(findings: try trailerFindings(), highestNumber: file.highestNumber)
        var visited: Set<Int> = [file.root.number]
        var pending = [file.root]
        while let reference = pending.popLast() {
            try Task.checkCancellation()
            guard let object = try file.object(reference) else { continue }
            let changes = try changes(in: object)
            survey.findings.formUnion(changes.findings)
            survey.count += 1
            for next in changes.references {
                survey.highestNumber = max(survey.highestNumber, next.number)
                if visited.insert(next.number).inserted { pending.append(next) }
            }
            try body(object.reference, Self.apply(changes.edits, to: object), changes.contents ?? object.contents)
        }
        return survey
    }

    private func trailerFindings() throws -> Set<MetadataReport.Finding> {
        var findings: Set<MetadataReport.Finding> = file.hasPreviousVersions ? [.previousVersions] : []
        for entry in try file.information.flatMap(file.resolve)?.entries ?? [] where try isText(entry.node) {
            findings.insert(entry.key == "Creator" ? .software : MetadataCleaner.finding(for: entry.key, in: "") ?? .other)
        }
        return findings
    }

    private func isText(_ node: PDFNode) throws -> Bool {
        guard let value = try file.resolve(node), value.isString else { return false }
        return value.range.count > 2
    }

    private func changes(in object: PDFObject) throws -> Changes {
        var changes = Changes()
        try inspect(object.node, &changes)
        guard let contents = object.contents, let length = object.node["Length"] else { return changes }
        if try file.filters(of: object) == ["DCTDecode"] { changes.contents = try cleanedImage(contents, &changes.findings) }
        if length.reference != nil || changes.contents != nil {
            changes.references.removeAll { $0 == length.reference }
            changes.edits.append(Edit(range: length.range, replacement: Data(String(changes.contents?.count ?? contents.count).utf8)))
        }
        return changes
    }

    private func inspect(_ node: PDFNode, _ changes: inout Changes) throws {
        switch node.value {
        case let .reference(reference): changes.references.append(reference)
        case let .array(elements): for element in elements { try inspect(element, &changes) }
        case let .dictionary(entries):
            if node["ByteRange"]?.elements != nil { throw MetadataError.signed }
            for entry in entries {
                if let findings = try personalData(in: entry, of: node) {
                    changes.findings.formUnion(findings)
                    changes.edits.append(Edit(range: entry.range))
                } else {
                    try inspect(entry.node, &changes)
                }
            }
        case .scalar, .integer, .name, .string: break
        }
    }

    private func personalData(in entry: PDFEntry, of owner: PDFNode) throws -> Set<MetadataReport.Finding>? {
        switch entry.key {
        case "Metadata":
            guard let reference = entry.node.reference else { return nil }
            guard let object = try file.object(reference) else { return [] }
            guard object.node["Type"]?.name == "Metadata" || object.node["Subtype"]?.name == "XML" else { return nil }
            return findings(inPacket: object)
        case "CreatorInfo": return try file.resolve(entry.node)?.entries == nil ? nil : [.software]
        case _ where Self.applicationKeys.contains(entry.key): return try file.resolve(entry.node)?.entries == nil ? nil : [.other]
        case _ where Self.dateKeys.contains(entry.key): return try isDate(entry.node) ? [.date] : nil
        case "M": return try owner["Rect"] != nil && isDate(entry.node) ? [.date] : nil
        case "T":
            guard owner["Rect"] != nil, let subtype = owner["Subtype"]?.name, subtype != "Widget" else { return nil }
            return try file.resolve(entry.node)?.isString == true ? [.author] : nil
        default: return nil
        }
    }

    private func isDate(_ node: PDFNode) throws -> Bool { try file.resolve(node)?.isString == true }

    private func findings(inPacket object: PDFObject) -> Set<MetadataReport.Finding> {
        guard let packet = try? file.decode(object), let metadata = CGImageMetadataCreateFromXMPData(Data(packet) as CFData) else { return [.other] }
        let found = Set(MetadataCleaner.names(in: metadata).compactMap { MetadataCleaner.finding(for: $0.name, in: $0.group) })
        return found.isEmpty ? [.other] : found
    }

    private func cleanedImage(_ contents: Data, _ findings: inout Set<MetadataReport.Finding>) throws -> Data? {
        let found = CGImageSourceCreateWithData(Data(contents) as CFData, nil).map(MetadataCleaner.findings) ?? []
        guard let cleaned = JPEGFile(contents: Data(contents)).mainImage(keepsExif: false) else {
            guard found.isEmpty else { throw MetadataError.notCleaned }
            return nil
        }
        findings.formUnion(found)
        return cleaned.count < contents.count ? cleaned : nil
    }

    private static func apply(_ edits: [Edit], to object: PDFObject) -> Data {
        var result = Data()
        var position = object.node.range.lowerBound
        for edit in edits.sorted(by: { $0.range.lowerBound < $1.range.lowerBound }) {
            result.append(object.source[position ..< edit.range.lowerBound])
            result.append(edit.replacement)
            position = edit.range.upperBound
        }
        result.append(object.source[position ..< object.node.range.upperBound])
        return result
    }
}
