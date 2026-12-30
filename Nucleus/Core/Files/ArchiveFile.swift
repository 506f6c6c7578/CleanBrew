import Foundation

package struct ArchiveFile: Hashable, Sendable {
    enum Container: Hashable, Sendable {
        case tape
        case zstandardTape
        case other
    }

    private static let fileExtensions: Set<String> = [
        "zip", "zipx", "7z", "rar", "tar", "tgz", "taz", "tbz", "tbz2", "txz", "tlz", "tzst", "gz", "bz2", "xz", "zst", "lzma", "z",
        "cab", "arj", "lzh", "lha", "cpio", "rpm", "deb", "wim", "xar", "iso", "jar",
    ]
    private static let tapeExtensions: Set<String> = ["tar", "tgz", "taz", "tbz", "tbz2", "txz", "tlz"]
    private static let compressedTapeExtensions: Set<String> = ["gz", "bz2", "xz", "lzma", "z"]

    package let url: URL
    package let volumes: [URL]

    package init(_ url: URL) {
        let volumes = Self.volumes(of: url.standardizedFileURL)
        self.url = volumes[0]
        self.volumes = volumes
    }

    package static func isArchive(_ url: URL) -> Bool {
        FileInspector.kind(of: url.path) == .regularFile && hasArchiveName(url.lastPathComponent)
    }

    package static func hasArchiveName(_ name: String) -> Bool {
        fileExtensions.contains((name as NSString).pathExtension.lowercased()) || VolumePattern.allCases.contains { $0.number(in: name) != nil }
    }

    package var baseName: String {
        var name = url.lastPathComponent as NSString
        if VolumePattern.numbered.number(in: name as String) != nil { name = name.deletingPathExtension as NSString }
        if let part = (name as String).range(of: #"\.part\d+\.rar$"#, options: [.regularExpression, .caseInsensitive]) {
            return (name as String).replacingCharacters(in: part, with: "")
        }
        let stem = name.deletingPathExtension as NSString
        let base = stem.pathExtension.lowercased() == "tar" ? stem.deletingPathExtension : stem as String
        return base.isEmpty ? name as String : base
    }

    var container: Container {
        let name = url.lastPathComponent.lowercased() as NSString
        let isWrappedTape = (name.deletingPathExtension as NSString).pathExtension == "tar"
        return switch name.pathExtension {
        case let value where Self.tapeExtensions.contains(value): .tape
        case let value where isWrappedTape && Self.compressedTapeExtensions.contains(value): .tape
        case "tzst": .zstandardTape
        case "zst" where isWrappedTape: .zstandardTape
        default: .other
        }
    }

    package var size: Int64 {
        volumes.compactMap { FileInspector.fileStatus(of: $0.path)?.size }.reduce(0, +)
    }

    private static func volumes(of url: URL) -> [URL] {
        let name = url.lastPathComponent
        let folder = url.deletingLastPathComponent()
        guard let pattern = VolumePattern.allCases.first(where: { $0.isMember(name) }),
              let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path)
        else { return [url] }
        let prefix = pattern.prefix(of: name)
        let volumes = names
            .filter { pattern.isMember($0) && pattern.prefix(of: $0) == prefix }
            .map { (name: $0, number: pattern.number(in: $0) ?? -1) }
            .sorted { $0.number < $1.number }
        guard volumes.count > 1 else { return [url] }
        return volumes.map { folder.appending(path: $0.name) }
    }
}

enum VolumePattern: CaseIterable {
    case numbered
    case part
    case legacyRAR
    case spannedZIP

    private var expression: String {
        switch self {
        case .numbered: #"^(.+)\.(\d{3})$"#
        case .part: #"^(.+\.part)(\d{1,6})\.rar$"#
        case .legacyRAR: #"^(.+)\.(?:rar|r(\d{2,4}))$"#
        case .spannedZIP: #"^(.+)\.(?:zip|z(\d{2,4}))$"#
        }
    }

    func isMember(_ name: String) -> Bool { match(name) != nil }

    func prefix(of name: String) -> String? { group(1, in: name)?.lowercased() }

    func number(in name: String) -> Int? { group(2, in: name).flatMap { Int($0) } }

    private func match(_ name: String) -> NSTextCheckingResult? {
        let expression = try? NSRegularExpression(pattern: expression, options: .caseInsensitive)
        return expression?.firstMatch(in: name, range: NSRange(name.startIndex..., in: name))
    }

    private func group(_ index: Int, in name: String) -> String? {
        match(name).flatMap { Range($0.range(at: index), in: name) }.map { String(name[$0]) }
    }
}
