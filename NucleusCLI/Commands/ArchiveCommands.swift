import Foundation
import NucleusCore

struct ArchiveCommands {
    private let context: Context
    private let invocation: Invocation
    private let service = ArchiveService()

    init(context: Context, invocation: Invocation) {
        self.context = context
        self.invocation = invocation
    }

    private var isSimulation: Bool { context.isSimulation(invocation) }
    private var currentFolder: URL { URL(filePath: FileManager.default.currentDirectoryPath) }

    func list() async throws {
        guard !invocation.operands.isEmpty else { throw InvocationError.missingArchive }
        let (listing, _) = try await open(URL(filePath: invocation.name))
        try invocation.output.write(.object([
            "path": .text(listing.archive.url.path), "volumes": JSONField(listing.archive.volumes.map(\.lastPathComponent)),
            "fileCount": JSONField(listing.fileCount), "sizeBytes": .integer(listing.size), "archiveSizeBytes": .integer(listing.archiveSize),
            "isEncrypted": .boolean(listing.isEncrypted),
            "concerns": .list(listing.concerns.map { .object(["kind": .text($0.kind.rawValue), "items": JSONField($0.items)]) }),
            "entries": .list(listing.entries.map { entry in
                .object([
                    "path": .text(entry.path), "kind": .text(entry.kind.rawValue), "sizeBytes": .integer(entry.size),
                    "modificationDate": JSONField(entry.modification), "isEncrypted": .boolean(entry.isEncrypted), "linkTarget": JSONField(entry.linkTarget),
                ])
            }),
        ])) {
            for entry in listing.entries {
                Terminal.printColumns(entry.kind == .file ? Terminal.size(entry.size) : "-", Self.printable(entry.path + (entry.kind == .folder ? "/" : "")))
            }
            print(String(localized: "\(listing.fileCount) fichiers, \(Terminal.size(listing.size)) une fois extraits"))
            for concern in listing.concerns { Terminal.printColumns(String(localized: concern.kind.title), String(localized: concern.kind.explanation)) }
        }
    }

    func extract() async throws {
        guard !invocation.operands.isEmpty else { throw InvocationError.missingArchive }
        var hasFailed = false
        for operand in invocation.operands {
            do {
                try await extract(URL(filePath: operand), hasFailed: &hasFailed)
            } catch let error as RecordedError where !(error.error is CancellationError) {
                Terminal.printError("\(operand) : \(error.localizedDescription)")
                hasFailed = true
            }
        }
        if isSimulation { print(String(localized: "Simulation : rien n'a été extrait.")) }
        if hasFailed { throw ExitCode.failure }
    }

    func compress() async throws {
        guard let name = invocation.operands.first else { throw InvocationError.missingArchive }
        let sources = invocation.operands.dropFirst().map { URL(filePath: $0).standardizedFileURL }
        guard !sources.isEmpty else { throw InvocationError.missingFile }
        let target = URL(filePath: name)
        guard let format = ArchiveFormat(fileName: target.lastPathComponent) else { throw InvocationError.unknownArchiveFormat(target.lastPathComponent) }
        var recipe = ArchiveRecipe(name: ArchiveFile(target).baseName, format: format)
        if invocation.asksPassword { recipe.password = try newPassword(for: format) }
        let folder = target.deletingLastPathComponent()
        guard !isSimulation else {
            let planned = try service.plannedArchive(recipe, in: folder)
            try await context.record(.archives, planned.lastPathComponent, invocation) { _ in Terminal.printColumns(planned.path) }
            return print(String(localized: "Simulation : aucune archive n'a été créée."))
        }
        let progress = WorkProgress()
        let archives = try await context.record(.archives, target.lastPathComponent, invocation) { log in
            try await Terminal.tracking(progress) { try await service.create(recipe, from: sources, in: folder, progress: progress, log: log) }
        }
        for archive in archives { Terminal.printColumns(archive.path) }
    }

    private func extract(_ url: URL, hasFailed: inout Bool) async throws {
        let extraction = try await context.record(.archives, url.lastPathComponent, invocation) { log -> ArchiveExtraction? in
            let (listing, password) = try await open(url)
            guard !isSimulation else {
                Terminal.printColumns(service.plannedDestination(of: listing, in: currentFolder).path)
                return nil
            }
            let progress = WorkProgress()
            return try await unlocking(url.lastPathComponent, password) { password in
                try await Terminal.tracking(progress) {
                    try await service.extract(listing, password: password, to: currentFolder, progress: progress, log: log)
                }
            }.0
        }
        guard let extraction else { return }
        Terminal.printColumns(Self.printable(extraction.url.path), String(localized: "\(extraction.fileCount) fichiers"))
        for problem in extraction.problems { Terminal.printError("\(Self.printable(problem.url.path)) : \(problem.problem ?? "")") }
        if !extraction.problems.isEmpty { hasFailed = true }
    }

    private func open(_ url: URL) async throws -> (ArchiveListing, String?) {
        try await unlocking(url.lastPathComponent, nil) { try await service.open(url, password: $0) }
    }

    private func unlocking<Output>(_ name: String, _ password: String?, _ operation: (String?) async throws -> Output) async throws -> (Output, String?) {
        do {
            return (try await operation(password), password)
        } catch ArchiveError.passwordRequired {
            guard let answer = Terminal.password(String(localized: "Mot de passe de \(name) :")) else { throw ArchiveError.passwordRequired }
            return (try await operation(answer), answer)
        }
    }

    private func newPassword(for format: ArchiveFormat) throws -> String {
        guard format.supportsPassword else { throw InvocationError.passwordUnsupported }
        guard let password = Terminal.password(String(localized: "Nouveau mot de passe :")) else { throw ArchiveError.passwordRequired }
        try ArchiveService.validate(password, for: format)
        guard Terminal.password(String(localized: "Confirmez le mot de passe :")) == password else { throw InvocationError.differentPasswords }
        return password
    }

    private static func printable(_ text: String) -> String {
        text.unicodeScalars.map { $0.properties.generalCategory == .control || $0.properties.generalCategory == .format ? "?" : String($0) }.joined()
    }
}
