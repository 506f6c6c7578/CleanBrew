import Foundation

package struct ArchiveEntry: Hashable, Sendable {
    package enum Kind: String, Sendable {
        case folder
        case file
        case link
    }

    package let path: String
    package let kind: Kind
    package let size: Int64
    package var packedSize: Int64?
    package var modification: Date?
    package var isEncrypted = false
    package var linkTarget: String?

    var components: [String] { path.split(separator: "/").map(String.init).filter { $0 != "." } }
}

package struct ArchiveNode: Identifiable, Hashable, Sendable {
    package let id: String
    package let name: String
    package internal(set) var kind: ArchiveEntry.Kind
    package internal(set) var size: Int64 = 0
    package internal(set) var packedSize: Int64 = 0
    package internal(set) var modification: Date?
    package internal(set) var isEncrypted = false
    package internal(set) var linkTarget: String?

    package var parent: String { (id as NSString).deletingLastPathComponent }
}

package struct ArchiveConcern: Identifiable, Hashable, Sendable {
    package enum Kind: String, CaseIterable, Sendable {
        case outsidePaths
        case escapingLinks
        case disguisedNames
        case programs
        case expansion
    }

    package let kind: Kind
    package let items: [String]

    package var id: Kind { kind }
}

package struct ArchiveListing: Hashable, Sendable {
    static let macMetadataFolder = "__MACOSX"

    package let archive: ArchiveFile
    package let entries: [ArchiveEntry]
    package let concerns: [ArchiveConcern]
    package let fileCount: Int
    package let size: Int64
    package let archiveSize: Int64
    let hasMacMetadata: Bool
    private let nodes: [String: ArchiveNode]
    private let children: [String: [String]]

    init(archive: ArchiveFile, entries: [ArchiveEntry]) {
        self.archive = archive
        hasMacMetadata = entries.contains { $0.components.first == Self.macMetadataFolder }
        let visible = entries.filter { $0.components.first != Self.macMetadataFolder && !$0.components.isEmpty }
        self.entries = visible
        archiveSize = archive.size
        fileCount = visible.count { $0.kind != .folder }
        size = visible.reduce(0) { $0 + $1.size }
        (nodes, children) = Self.tree(of: visible)
        concerns = ArchiveConcern.concerns(in: visible, size: size, archiveSize: archiveSize)
    }

    package var isEncrypted: Bool { entries.contains(where: \.isEncrypted) }

    package func node(_ id: String) -> ArchiveNode? { nodes[id] }

    package func contents(of folder: String) -> [ArchiveNode] { (children[folder] ?? []).compactMap { nodes[$0] } }

    package func search(_ text: String) -> [ArchiveNode] {
        nodes.values.filter { $0.name.localizedStandardContains(text) }
    }

    func entries(in selection: Set<String>) -> [ArchiveEntry] {
        entries.filter { entry in
            var path = ""
            return entry.components.contains { component in
                path = path.isEmpty ? component : path + "/" + component
                return selection.contains(path)
            }
        }
    }

    private static func tree(of entries: [ArchiveEntry]) -> ([String: ArchiveNode], [String: [String]]) {
        var nodes: [String: ArchiveNode] = [:]
        var children: [String: [String]] = [:]
        for entry in entries {
            var parent = ""
            let components = entry.components
            for (index, name) in components.enumerated() {
                let id = parent.isEmpty ? name : parent + "/" + name
                let isLast = index == components.count - 1
                if nodes[id] == nil {
                    nodes[id] = ArchiveNode(id: id, name: name, kind: .folder)
                    children[parent, default: []].append(id)
                }
                nodes[id]?.size += entry.size
                nodes[id]?.packedSize += entry.packedSize ?? 0
                if isLast {
                    if children[id] == nil { nodes[id]?.kind = entry.kind }
                    nodes[id]?.modification = entry.modification
                    nodes[id]?.isEncrypted = entry.isEncrypted
                    nodes[id]?.linkTarget = entry.linkTarget
                }
                parent = id
            }
        }
        for id in children.keys { nodes[id]?.kind = .folder }
        return (nodes, children)
    }
}

extension ArchiveConcern.Kind {
    package var title: LocalizedStringResource {
        switch self {
        case .outsidePaths: "Des chemins visent un dossier hors de l'archive"
        case .escapingLinks: "Des liens mènent hors de l'archive"
        case .disguisedNames: "Des noms cachent leur vrai type"
        case .programs: "Contient des programmes"
        case .expansion: "Prend beaucoup plus de place une fois extraite"
        }
    }

    package var explanation: LocalizedStringResource {
        switch self {
        case .outsidePaths: "Ces fichiers sont extraits dans le dossier choisi, ou laissés de côté."
        case .escapingLinks: "Ces liens ne seront pas extraits."
        case .disguisedNames: "Un programme se fait passer pour un document. Ne l'ouvrez pas sans être sûr de sa provenance."
        case .programs: "Ouvrez-les seulement si vous connaissez leur provenance."
        case .expansion: "Vérifiez la place disponible. Nucleus s'arrête avant de remplir le disque."
        }
    }

    package var isCritical: Bool { self == .disguisedNames }
}

extension ArchiveConcern {
    private static let suspiciousRatio: Int64 = 100
    private static let suspiciousSize: Int64 = 1_000_000_000
    private static let programExtensions: Set<String> = [
        "app", "pkg", "mpkg", "dmg", "command", "tool", "sh", "zsh", "scpt", "applescript", "workflow", "action", "terminal", "jar", "exe",
        "msi", "bat", "cmd", "ps1", "vbs", "scr", "mobileconfig", "prefpane", "kext", "webloc", "fileloc", "inetloc",
    ]
    private static let documentExtensions: Set<String> = [
        "pdf", "doc", "docx", "xls", "xlsx", "ppt", "pptx", "txt", "rtf", "jpg", "jpeg", "png", "gif", "heic", "mp3", "mp4", "mov", "csv",
    ]
    private static let reorderingCharacters: Set<Unicode.Scalar> = Set(
        (0x202A ... 0x202E).compactMap(Unicode.Scalar.init) + (0x2066 ... 0x2069).compactMap(Unicode.Scalar.init)
    )

    static func concerns(in entries: [ArchiveEntry], size: Int64, archiveSize: Int64) -> [ArchiveConcern] {
        var items: [Kind: [String]] = [:]
        var programs: Set<String> = []
        for entry in entries {
            if entry.path.hasPrefix("/") || entry.components.contains("..") { items[.outsidePaths, default: []].append(entry.path) }
            if let target = entry.linkTarget, !target.isEmpty, !ArchiveLink.staysInside(target, allowedParents: entry.components.count - 1) {
                items[.escapingLinks, default: []].append(entry.path)
            }
            if isDisguised(entry.components.last ?? "") { items[.disguisedNames, default: []].append(entry.path) }
            if let index = entry.components.firstIndex(where: isProgram), entry.kind != .folder || index == entry.components.count - 1 {
                programs.insert(entry.components[...index].joined(separator: "/"))
            }
        }
        if !programs.isEmpty { items[.programs] = programs.sorted() }
        if size > suspiciousSize, archiveSize > 0, size / archiveSize >= suspiciousRatio { items[.expansion] = [] }
        return Kind.allCases.compactMap { kind in items[kind].map { ArchiveConcern(kind: kind, items: $0) } }
    }

    static func isDisguised(_ name: String) -> Bool {
        if name.unicodeScalars.contains(where: reorderingCharacters.contains) { return true }
        let stem = (name as NSString).deletingPathExtension.trimmingCharacters(in: .whitespaces) as NSString
        return isProgram(name) && documentExtensions.contains(stem.pathExtension.lowercased())
    }

    private static func isProgram(_ name: String) -> Bool { programExtensions.contains((name as NSString).pathExtension.lowercased()) }
}

enum ArchiveLink {
    static func staysInside(_ target: String, allowedParents: Int) -> Bool {
        guard !target.hasPrefix("/"), allowedParents >= 0 else { return false }
        let components = target.split(separator: "/").filter { $0 != "." }
        let parents = components.prefix { $0 == ".." }.count
        return parents <= allowedParents && !components.dropFirst(parents).contains("..")
    }
}
