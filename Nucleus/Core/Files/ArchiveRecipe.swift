import Foundation

package enum ArchiveFormat: String, CaseIterable, Identifiable, Sendable {
    case zip
    case sevenZip = "7z"
    case tar
    case gzipTape = "tar.gz"
    case bzip2Tape = "tar.bz2"
    case xzTape = "tar.xz"

    package var id: Self { self }
    package var supportsPassword: Bool { [.zip, .sevenZip].contains(self) }
    package var supportsHiddenNames: Bool { self == .sevenZip }
    package var supportsVolumes: Bool { [.zip, .sevenZip].contains(self) }
    package var supportsLevels: Bool { self != .tar }

    package var explanation: LocalizedStringResource {
        switch self {
        case .zip: "Le plus répandu : s'ouvre sur tous les ordinateurs, sans rien installer."
        case .sevenZip: "Le plus compact en général. Peut aussi cacher le nom des fichiers. Demande une application comme Nucleus ou 7-Zip."
        case .tar: "Regroupe les fichiers sans les compresser. Garde les autorisations et les liens."
        case .gzipTape: "Courant sous Linux et macOS. Compression rapide."
        case .bzip2Tape: "Courant sous Linux et macOS. Plus compact que gzip, mais plus lent."
        case .xzTape: "Courant sous Linux et macOS. Très compact, mais plus lent."
        }
    }

    package init?(fileName: String) {
        let name = fileName.lowercased()
        let aliases = ["tgz": Self.gzipTape, "tbz2": .bzip2Tape, "txz": .xzTape]
        let match = Self.allCases.sorted { $0.rawValue.count > $1.rawValue.count }.first { name.hasSuffix("." + $0.rawValue) }
        guard let format = match ?? aliases[(name as NSString).pathExtension] else { return nil }
        self = format
    }

    var sevenZipType: String {
        switch self {
        case .zip: "zip"
        case .sevenZip: "7z"
        case .tar: "tar"
        case .gzipTape: "gzip"
        case .bzip2Tape: "bzip2"
        case .xzTape: "xz"
        }
    }
}

package struct ArchiveRecipe: Hashable, Sendable {
    package enum Level: Int, CaseIterable, Identifiable, Sendable {
        case store = 0
        case fast = 1
        case normal = 5
        case maximum = 9

        package var id: Self { self }

        package var title: LocalizedStringResource {
            switch self {
            case .store: "Sans compression"
            case .fast: "Rapide"
            case .normal: "Normale"
            case .maximum: "Maximale"
            }
        }
    }

    package static let volumeSizes: [Int64] = [25_000_000, 100_000_000, 1_000_000_000, 4_000_000_000]

    package var name: String
    package var format: ArchiveFormat
    package var level = Level.normal
    package var password: String?
    package var hidesNames = true
    package var volumeSize: Int64?
    package var skipsSystemFiles = true

    package init(name: String, format: ArchiveFormat = .zip) {
        self.name = name
        self.format = format
    }

    package static func suggestedName(for sources: [URL]) -> String {
        guard sources.count == 1, let source = sources.first else { return String(localized: "Archive") }
        return FileInspector.kind(of: source.path) == .directory ? source.lastPathComponent : source.deletingPathExtension().lastPathComponent
    }
}
