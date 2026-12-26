import Foundation

package enum CommandLineToolError: LocalizedError, Sendable {
    case unavailable
    case temporaryLocation
    case nameTaken(String)
    case notLinked

    package var errorDescription: String? {
        switch self {
        case .unavailable: "Cette version de Nucleus ne contient pas la commande"
        case .temporaryLocation: "Déplacez d'abord Nucleus dans le dossier Applications"
        case let .nameTaken(path): "Un autre programme utilise déjà \(path)"
        case .notLinked: "Le lien vers la commande n'a pas pu être modifié"
        }
    }
}

package struct CommandLineToolInstaller: Sendable {
    private static let commandName = "nucleus"
    private static let toolPath = "Contents/MacOS/nucleus-cli"
    private static let temporaryLocations = ["/Volumes/", "/AppTranslocation/"]

    private let tool: URL
    private let directories: [URL]
    private let administrator: AdministratorRunner

    package init(
        application: URL,
        directories: [URL] = [URL(filePath: "/opt/homebrew/bin"), URL(filePath: "/usr/local/bin")],
        runner: any CommandRunning = ProcessRunner()
    ) {
        tool = application.appending(path: Self.toolPath)
        self.directories = directories
        administrator = AdministratorRunner(runner: runner)
    }

    package var isAvailable: Bool { FileInspector.kind(of: tool.path) == .regularFile }

    package var installedLink: URL? {
        links.first { destination(of: $0) == tool.path }
    }

    package func install() async throws {
        guard isAvailable else { throw CommandLineToolError.unavailable }
        guard !Self.temporaryLocations.contains(where: tool.path.contains) else { throw CommandLineToolError.temporaryLocation }
        guard installedLink == nil else { return }
        guard let directory = directories.first(where: isWritable) ?? directories.last else { throw CommandLineToolError.notLinked }
        let link = directory.appending(path: Self.commandName)
        guard !FileInspector.exists(link.path) || isNucleusLink(link) else { throw CommandLineToolError.nameTaken(link.path) }
        if isWritable(directory) {
            if FileInspector.exists(link.path) { try FileManager.default.removeItem(at: link) }
            try FileManager.default.createSymbolicLink(at: link, withDestinationURL: tool)
        } else {
            let removal = FileInspector.exists(link.path) ? [["/bin/rm", link.path]] : []
            try await runAsAdministrator(
                [["/bin/mkdir", "-p", directory.path]] + removal + [["/bin/ln", "-s", tool.path, link.path]]
            )
        }
        guard installedLink != nil else { throw CommandLineToolError.notLinked }
    }

    package func uninstall() async throws {
        guard let link = installedLink else { return }
        if isWritable(link.deletingLastPathComponent()) {
            try FileManager.default.removeItem(at: link)
        } else {
            try await runAsAdministrator([["/bin/rm", link.path]])
        }
        guard installedLink == nil else { throw CommandLineToolError.notLinked }
    }

    private var links: [URL] { directories.map { $0.appending(path: Self.commandName) } }

    private func isWritable(_ directory: URL) -> Bool {
        FileInspector.kind(of: directory.path) == .directory && FileManager.default.isWritableFile(atPath: directory.path)
    }

    private func isNucleusLink(_ link: URL) -> Bool {
        destination(of: link)?.hasSuffix("/Nucleus.app/" + Self.toolPath) == true
    }

    private func destination(of link: URL) -> String? {
        try? FileManager.default.destinationOfSymbolicLink(atPath: link.path)
    }

    private func runAsAdministrator(_ commands: [[String]]) async throws {
        try await administrator.run(commands, sequence: .stopAtFirstFailure, prompt: "Nucleus veut modifier la commande nucleus.")
    }
}
