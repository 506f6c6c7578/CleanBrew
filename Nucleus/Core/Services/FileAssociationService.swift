import AppKit
import UniformTypeIdentifiers

package struct FileAssociation: Identifiable, Hashable, Sendable {
    package struct Handler: Identifiable, Hashable, Sendable {
        package let url: URL

        package var id: String { url.path }
        package var name: String { url.deletingPathExtension().lastPathComponent }
    }

    package let fileExtension: String
    package let typeName: String
    package let current: Handler?
    package let candidates: [Handler]

    package var id: String { fileExtension }
}

package enum FileAssociationError: DescribedError, Sendable {
    case unknownType
    case unchanged
    case rebuildFailed

    package var message: LocalizedStringResource {
        switch self {
        case .unknownType: "macOS ne connaît pas ce type de fichier"
        case .unchanged: "macOS a conservé l'application précédente"
        case .rebuildFailed: "macOS n'a pas reconstruit la liste des applications"
        }
    }
}

package struct FileAssociationService: Sendable {
    package static let commonExtensions = [
        "txt", "md", "json", "xml", "yaml", "csv", "log", "sh", "py", "js", "ts", "css", "swift", "sql",
        "pdf", "docx", "xlsx", "pptx", "png", "jpg", "heic", "svg", "webp", "gif",
        "mp3", "flac", "wav", "mp4", "mov", "mkv", "zip", "7z", "rar", "dmg",
    ]

    private static let lsregister = URL(
        filePath: "/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
    )

    private let runner: any CommandRunning

    package init(runner: any CommandRunning = ProcessRunner()) {
        self.runner = runner
    }

    package func association(for fileExtension: String) -> FileAssociation? {
        guard let type = Self.type(for: fileExtension) else { return nil }
        let workspace = NSWorkspace.shared
        return FileAssociation(
            fileExtension: fileExtension.lowercased(),
            typeName: type.localizedDescription ?? type.identifier,
            current: workspace.urlForApplication(toOpen: type).map(FileAssociation.Handler.init),
            candidates: workspace.urlsForApplications(toOpen: type)
                .map(FileAssociation.Handler.init)
                .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        )
    }

    package func setHandler(_ handler: FileAssociation.Handler, for association: FileAssociation) async throws {
        guard let type = Self.type(for: association.fileExtension) else { throw FileAssociationError.unknownType }
        try await NSWorkspace.shared.setDefaultApplication(at: handler.url, toOpen: type)
        guard NSWorkspace.shared.urlForApplication(toOpen: type)?.path == handler.url.path else {
            throw FileAssociationError.unchanged
        }
    }

    package func rebuildApplicationList() async throws {
        let arguments = ["-gc", "-r", "-f", "-apps", "system,local,user"]
        guard try await runner.run(Command(executable: Self.lsregister, arguments: arguments)).status == 0 else {
            throw FileAssociationError.rebuildFailed
        }
    }

    private static func type(for fileExtension: String) -> UTType? {
        guard fileExtension.wholeMatch(of: #/[A-Za-z0-9][A-Za-z0-9+_\-]{0,15}/#) != nil,
              let type = UTType(filenameExtension: fileExtension), !type.isDynamic
        else { return nil }
        return type
    }
}
