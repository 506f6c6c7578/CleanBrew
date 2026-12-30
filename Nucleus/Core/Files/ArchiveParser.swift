import Foundation

enum ArchiveParser {
    private static let separator = " = "

    static func sevenZipEntries(_ output: String) -> [ArchiveEntry] {
        var entries: [ArchiveEntry] = []
        var fields: [Substring: Substring] = [:]
        func finish() {
            if let entry = sevenZipEntry(fields) { entries.append(entry) }
            fields = [:]
        }
        for line in output.split(separator: "\n", omittingEmptySubsequences: false) {
            guard !line.isEmpty else {
                finish()
                continue
            }
            guard let range = line.range(of: separator) else { continue }
            if fields[line[..<range.lowerBound]] == nil { fields[line[..<range.lowerBound]] = line[range.upperBound...] }
        }
        finish()
        return entries
    }

    private static func sevenZipEntry(_ fields: [Substring: Substring]) -> ArchiveEntry? {
        guard let path = fields["Path"], !path.isEmpty else { return nil }
        let attributes = fields["Attributes"] ?? ""
        let mode = attributes.split(separator: " ").last(where: { $0.count >= 10 }) ?? ""
        let target = fields["Symbolic Link"].flatMap { $0.isEmpty ? nil : String($0) }
        let isFolder = fields["Folder"] == "+" || attributes.hasPrefix("D") || mode.hasPrefix("d")
        return ArchiveEntry(
            path: String(path),
            kind: isFolder ? .folder : mode.hasPrefix("l") || target != nil ? .link : .file,
            size: isFolder ? 0 : max(0, fields["Size"].flatMap { Int64($0) } ?? 0),
            packedSize: fields["Packed Size"].flatMap { Int64($0) },
            modification: fields["Modified"].flatMap(date),
            isEncrypted: fields["Encrypted"] == "+",
            linkTarget: target
        )
    }

    private static func date(_ text: Substring) -> Date? {
        let parts = text.prefix(19).split(whereSeparator: { "- :".contains($0) }).compactMap { Int($0) }
        guard parts.count == 6 else { return nil }
        return Calendar(identifier: .gregorian).date(from: DateComponents(
            year: parts[0], month: parts[1], day: parts[2], hour: parts[3], minute: parts[4], second: parts[5]
        ))
    }

    static func tapeEntries(_ output: String) -> [ArchiveEntry] {
        output.split(separator: "\n").compactMap { line in
            guard line.hasPrefix("./") else { return nil }
            let words = line.split(separator: " ")
            let fields = Dictionary(words.dropFirst().compactMap { word -> (Substring, Substring)? in
                guard let separator = word.firstIndex(of: "=") else { return nil }
                return (word[..<separator], word[word.index(after: separator)...])
            }) { first, _ in first }
            let kind: ArchiveEntry.Kind = switch fields["type"] {
            case "dir": .folder
            case "link": .link
            default: .file
            }
            return ArchiveEntry(
                path: unescaped(words[0].dropFirst(2)),
                kind: kind,
                size: max(0, fields["size"].flatMap { Int64($0) } ?? 0),
                modification: fields["time"].flatMap { TimeInterval($0) }.map { Date(timeIntervalSince1970: $0) },
                linkTarget: fields["link"].map(unescaped)
            )
        }
    }

    static func unescaped(_ text: Substring) -> String {
        let bytes = Array(text.utf8)
        var result: [UInt8] = []
        var index = 0
        while index < bytes.count {
            if bytes[index] == UInt8(ascii: "\\"), index + 3 < bytes.count,
               let value = UInt8(String(decoding: bytes[index + 1 ... index + 3], as: UTF8.self), radix: 8) {
                result.append(value)
                index += 4
            } else {
                result.append(bytes[index])
                index += 1
            }
        }
        return String(decoding: result, as: UTF8.self)
    }

    static func percentage(in data: Data) -> Int? {
        String(decoding: data, as: UTF8.self).matches(of: #/(\d{1,3})%/#).last.flatMap { Int($0.1) }.map { min(100, $0) }
    }
}
