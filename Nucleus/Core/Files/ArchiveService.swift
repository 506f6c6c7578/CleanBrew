import Foundation
import UniformTypeIdentifiers

package struct ArchiveExtraction: Hashable, Sendable {
    package let url: URL
    package let fileCount: Int
    package let problems: [CleaningOutcome]
}

package struct ArchiveService: Sendable {
    private static let maximumProblems = 200
    private static let maximumZIPPasswordLength = 99

    private let tool: ArchiveTool

    package init(sevenZip: URL? = nil, runner: any CommandRunning = ProcessRunner()) {
        tool = ArchiveTool(sevenZip: sevenZip ?? ArchiveTool.bundledSevenZip, runner: runner)
    }

    package func open(_ url: URL, password: String? = nil) async throws -> ArchiveListing {
        let archive = ArchiveFile(url)
        try Self.validate(archive)
        guard archive.container != .zstandardTape else {
            return try await ArchiveWorkspace.with(near: FileManager.default.temporaryDirectory) { workspace in
                let tape = try await unwrap(archive, in: workspace, progress: nil)
                return ArchiveListing(archive: archive, entries: try await tapeEntries(of: tape))
            }
        }
        let entries = archive.container == .tape
            ? try await tapeEntries(of: archive.url)
            : try await sevenZipEntries(of: archive, password: password)
        return ArchiveListing(archive: archive, entries: entries)
    }

    package func test(_ archive: ArchiveFile, password: String? = nil, progress: WorkProgress? = nil) async throws {
        try Self.validate(archive)
        let command = try tool.command(
            tool.sevenZip, ["t", "-y", "-bsp1", "--", archive.url.path], reading: archive.volumes, timeout: ArchiveTool.testLimit,
            password: password
        )
        let result = try await run(command, size: archive.size, progress: progress)
        if let failure = result.failure(hasPassword: password != nil) { throw failure }
    }

    package func plannedDestination(of listing: ArchiveListing, selection: Set<String>? = nil, in folder: URL) -> URL {
        let entries = selection.map(listing.entries) ?? listing.entries
        let roots = Set(entries.compactMap(\.components.first))
        guard roots.count == 1, let root = roots.first else { return Self.availableURL(for: listing.archive.baseName, isFolder: true, in: folder) }
        return Self.availableURL(for: root, isFolder: listing.node(root)?.kind == .folder, in: folder)
    }

    package func extract(
        _ listing: ArchiveListing, selection: Set<String>? = nil, password: String? = nil, to folder: URL,
        progress: WorkProgress? = nil, log: LogOperation? = nil
    ) async throws -> ArchiveExtraction {
        guard FileInspector.canonicalPath(folder.path).flatMap(FileInspector.kind) == .directory, FileManager.default.isWritableFile(atPath: folder.path)
        else { throw ArchiveError.notWritable }
        let extraction = try await ArchiveWorkspace.with(near: folder) { workspace in
            let content = try await unpack(listing, selection: selection, password: password, in: workspace, progress: progress)
            let name = content.container == workspace.output ? listing.archive.baseName : content.container.lastPathComponent
            return ArchiveExtraction(
                url: try Self.place(content.container, named: name, in: folder), fileCount: content.fileCount, problems: content.problems
            )
        }
        await log?.write(String(localized: "Extrait dans \(extraction.url.path)"))
        await log?.write(extraction.problems)
        return extraction
    }

    package func preview(_ node: ArchiveNode, of listing: ArchiveListing, password: String? = nil) async throws -> ArchivePreview {
        let workspace = try ArchiveWorkspace(near: FileManager.default.temporaryDirectory)
        do {
            let content = try await unpack(listing, selection: [node.id], password: password, in: workspace, progress: nil)
            guard let file = Self.firstFile(in: content.container) else { throw ArchiveError.damaged }
            return ArchivePreview(file: file, workspace: workspace)
        } catch {
            await workspace.remove()
            throw error
        }
    }

    private func unpack(
        _ listing: ArchiveListing, selection: Set<String>?, password: String?, in workspace: ArchiveWorkspace, progress: WorkProgress?
    ) async throws -> (container: URL, fileCount: Int, problems: [CleaningOutcome]) {
        let archive = listing.archive
        try Self.validate(archive)
        let entries = selection.map(listing.entries) ?? listing.entries
        guard !entries.isEmpty else { throw ArchiveError.nothingSelected }
        guard password != nil || !entries.contains(where: \.isEncrypted) else { throw ArchiveError.passwordRequired }
        let size = entries.reduce(0) { $0 + $1.size }
        try ArchiveWorkspace.ensureSpace(for: size, at: workspace.folder)

        let usesTape = archive.container != .other || listing.hasMacMetadata && !listing.isEncrypted
        let list = try selection.map { _ in try Self.writeSelection(entries, usesTape: usesTape, in: workspace) }
        let result = try await workspace.watchingSpace {
            guard usesTape else {
                return try await run(sevenZipExtraction(of: archive, list: list, password: password, in: workspace), size: size, progress: progress)
            }
            let source = archive.container == .zstandardTape ? try await unwrap(archive, in: workspace, progress: progress) : archive.url
            return try await extractTape(source, list: list, count: entries.count, in: workspace, progress: progress)
        }
        let failure = result.failure(hasPassword: password != nil)
        if let failure, FileInspector.children(of: workspace.output).isEmpty || [.wrongPassword, .passwordRequired].contains(failure) { throw failure }
        let content = try workspace.secure(quarantine: QuarantineRecord.value(of: archive.url))
        guard content.fileCount > 0 || entries.allSatisfy({ $0.kind == .folder }) else { throw failure ?? .nothingSelected }
        let refused = content.refused.map { path in
            CleaningOutcome(url: URL(filePath: "/" + path), result: .refused(String(localized: "Lien vers l'extérieur de l'archive ou fichier spécial : non extrait")))
        }
        return (content.container, content.fileCount, refused + (failure == nil ? [] : Self.problems(in: result.text, archive: archive, usesTape: usesTape)))
    }

    private func sevenZipExtraction(of archive: ArchiveFile, list: URL?, password: String?, in workspace: ArchiveWorkspace) throws -> Command {
        try tool.command(
            tool.sevenZip,
            ["x", "-y", "-aou", "-spd", "-bsp1", "-scsUTF-8", "-o\(workspace.output.path)"] + (list.map { ["-i@\($0.path)"] } ?? [])
                + ["--", archive.url.path],
            reading: archive.volumes, writing: workspace.folder, password: password
        )
    }

    private func extractTape(
        _ source: URL, list: URL?, count: Int, in workspace: ArchiveWorkspace, progress: WorkProgress?
    ) async throws -> ArchiveTool.Output {
        progress?.start(.items, total: Int64(count))
        let command = try tool.command(
            ArchiveTool.tape,
            ["-x", "-v", "-o", "-f", source.path, "-C", workspace.output.path] + (list.map { ["--null", "-T", $0.path] } ?? []),
            reading: [source], writing: workspace.folder
        )
        return try await tool.run(command, onMessage: { progress?.advance(by: Int64($0.count { $0 == UInt8(ascii: "\n") })) })
    }

    private func unwrap(_ archive: ArchiveFile, in workspace: ArchiveWorkspace, progress: WorkProgress?) async throws -> URL {
        let folder = workspace.folder.appending(path: "tape")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        let command = try tool.command(
            tool.sevenZip, ["x", "-y", "-bsp1", "-o\(folder.path)", "--", archive.url.path], reading: archive.volumes, writing: workspace.folder
        )
        let result = try await workspace.watchingSpace { try await run(command, size: archive.size, progress: progress) }
        if let failure = result.failure(hasPassword: false) { throw failure }
        guard let tape = FileInspector.children(of: folder).first else { throw ArchiveError.damaged }
        return tape
    }

    private func sevenZipEntries(of archive: ArchiveFile, password: String?) async throws -> [ArchiveEntry] {
        let result = try await tool.list(tool.command(
            tool.sevenZip, ["l", "-slt", "-ba", "-sccUTF-8", "--", archive.url.path], reading: archive.volumes,
            timeout: ArchiveTool.listingLimit, password: password
        ))
        let entries = ArchiveParser.sevenZipEntries(result.outputText)
        let output = ArchiveTool.Output(status: result.status, text: result.errorText + (entries.isEmpty ? result.outputText : ""))
        if let failure = output.failure(hasPassword: password != nil), entries.isEmpty || failure != .damaged { throw failure }
        return entries
    }

    private func tapeEntries(of tape: URL) async throws -> [ArchiveEntry] {
        let result = try await tool.list(tool.command(
            ArchiveTool.tape, ["-c", "-f", "-", "--format=mtree", "--options=!all,type,size,time,link", "@" + tape.path], reading: [tape],
            timeout: ArchiveTool.listingLimit
        ))
        let entries = ArchiveParser.tapeEntries(result.outputText)
        if entries.isEmpty, result.status != 0 { throw ArchiveTool.Output(status: result.status, text: result.errorText).failure(hasPassword: false) ?? .damaged }
        return entries
    }

    func run(_ command: Command, size: Int64, progress: WorkProgress?) async throws -> ArchiveTool.Output {
        progress?.start(.bytes, total: size)
        var advanced: Int64 = 0
        return try await tool.run(command, onOutput: { data in
            guard let progress, let percentage = ArchiveParser.percentage(in: data) else { return }
            let completed = size / 100 * Int64(percentage)
            if completed > advanced { progress.advance(by: completed - advanced) }
            advanced = max(advanced, completed)
        })
    }

    private static func validate(_ archive: ArchiveFile) throws {
        guard let path = FileInspector.canonicalPath(archive.url.path) else { throw ArchiveError.unreadable(archive.url.lastPathComponent) }
        guard FileInspector.kind(of: path) == .regularFile else { throw ArchiveError.unsupported }
        if let unreadable = archive.volumes.first(where: { !FileManager.default.isReadableFile(atPath: $0.path) }) {
            throw ArchiveError.unreadable(unreadable.lastPathComponent)
        }
    }

    private static func writeSelection(_ entries: [ArchiveEntry], usesTape: Bool, in workspace: ArchiveWorkspace) throws -> URL {
        let list = workspace.folder.appending(path: "selection")
        let names = usesTape
            ? entries.map { $0.path.replacing(#/[\\*?\[\]]/#) { "\\" + $0.output } + "\0" }
            : entries.map { $0.path + "\n" }
        try Data(names.joined().utf8).write(to: list)
        return list
    }

    private static func problems(in text: String, archive: ArchiveFile, usesTape: Bool) -> [CleaningOutcome] {
        let paths = text.split(separator: "\n").compactMap { line -> String? in
            if usesTape { return line.hasPrefix("x ") ? nil : line.wholeMatch(of: #/(?:x )?(.+?): .+/#).map { String($0.1) } }
            return line.wholeMatch(of: #/ERROR: .+? : (.+)/#).map { String($0.1) }
        }
        .filter { $0 != "bsdtar" }
        let reason = String(localized: "N'a pas pu être extrait correctement")
        let names = Array(Set(paths.isEmpty ? [archive.url.lastPathComponent] : paths)).sorted().prefix(maximumProblems)
        return names.map { CleaningOutcome(url: URL(filePath: "/" + $0), result: .failed(reason)) }
    }

    private static func firstFile(in url: URL) -> URL? {
        var url = url
        while FileInspector.kind(of: url.path) == .directory {
            guard let child = FileInspector.children(of: url).first else { return nil }
            url = child
        }
        return FileInspector.kind(of: url.path) == .regularFile ? url : nil
    }

    static func availableURL(for name: String, isFolder: Bool, in folder: URL) -> URL {
        let fileExtension = (name as NSString).pathExtension
        let stem = (name as NSString).deletingPathExtension
        let isPackage = UTType(filenameExtension: fileExtension, conformingTo: .package).map { !$0.isDynamic } ?? false
        guard !fileExtension.isEmpty, !stem.isEmpty, !isFolder || isPackage else { return FileInspector.availableURL(named: name, in: folder) }
        return FileInspector.availableURL(named: stem, suffix: "." + fileExtension, in: folder)
    }

    static func place(_ item: URL, named name: String, in folder: URL) throws -> URL {
        let destination = availableURL(for: name, isFolder: FileInspector.kind(of: item.path) == .directory, in: folder)
        do {
            try FileManager.default.moveItem(at: item, to: destination)
        } catch {
            throw ArchiveError.notWritable
        }
        return destination
    }
}

package struct ArchivePreview: Sendable {
    package let file: URL
    fileprivate let workspace: ArchiveWorkspace

    package func remove() async { await workspace.remove() }
}

extension ArchiveService {
    package func plannedArchive(_ recipe: ArchiveRecipe, in folder: URL) throws -> URL {
        let name = recipe.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !name.hasPrefix("."), !name.contains("/"), !name.contains("\0"), name.utf8.count < 200 else { throw ArchiveError.invalidName }
        let suffix = "." + recipe.format.rawValue
        guard recipe.volumeSize != nil else { return FileInspector.availableURL(named: name, suffix: suffix, in: folder) }
        let first = FileInspector.availableURL(named: name, suffix: suffix + ".001", in: folder)
        return first.deletingPathExtension()
    }

    package func create(
        _ recipe: ArchiveRecipe, from sources: [URL], in folder: URL, progress: WorkProgress? = nil, log: LogOperation? = nil
    ) async throws -> [URL] {
        progress?.start(.items)
        try Self.validate(sources, recipe)
        let planned = try plannedArchive(recipe, in: folder)
        guard FileManager.default.isWritableFile(atPath: folder.path) else { throw ArchiveError.notWritable }
        let content = try Self.measure(sources)
        try ArchiveWorkspace.ensureSpace(for: content.size, at: folder)
        let archives = try await ArchiveWorkspace.with(near: folder) { workspace in
            let file = workspace.output.appending(path: planned.lastPathComponent)
            try await workspace.watchingSpace {
                if recipe.format.supportsPassword {
                    try await compress(sources, to: file, recipe, size: content.size, in: workspace, progress: progress)
                } else {
                    try await compressTape(sources, to: file, recipe, count: content.count, in: workspace, progress: progress)
                }
            }
            let parts = FileInspector.children(of: workspace.output).sorted { $0.lastPathComponent < $1.lastPathComponent }
            guard let first = parts.first else { throw ArchiveError.notCreated }
            do {
                try await test(ArchiveFile(first), password: recipe.password, progress: progress)
            } catch let error as ArchiveError {
                throw error == .missingTool ? error : .notVerified
            }
            return try Self.place(parts, in: folder)
        }
        for archive in archives { await log?.write(String(localized: "Archive créée : \(archive.path)")) }
        return archives
    }

    private func compress(
        _ sources: [URL], to file: URL, _ recipe: ArchiveRecipe, size: Int64, in workspace: ArchiveWorkspace, progress: WorkProgress?
    ) async throws {
        var options = ["a", "-y", "-snl", "-spd", "-bsp1", "-t\(recipe.format.sevenZipType)", "-mx=\(recipe.level.rawValue)"]
        if recipe.password != nil { options += ["-p"] + (recipe.format == .zip ? ["-mem=AES256"] : ["-mhe=\(recipe.hidesNames ? "on" : "off")"]) }
        if let volumeSize = recipe.volumeSize { options.append("-v\(volumeSize)b") }
        if recipe.skipsSystemFiles { options += ["-xr!.DS_Store", "-xr!._*", "-xr!__MACOSX"] }
        try await finish(run(
            tool.command(
                tool.sevenZip, options + [file.path, "--"] + sources.map(\.path), reading: sources,
                listing: Set(sources.map { $0.deletingLastPathComponent() }), writing: workspace.folder, password: recipe.password
            ),
            size: size, progress: progress
        ))
    }

    private func compressTape(
        _ sources: [URL], to file: URL, _ recipe: ArchiveRecipe, count: Int64, in workspace: ArchiveWorkspace, progress: WorkProgress?
    ) async throws {
        let tape = recipe.format == .tar ? file : workspace.folder.appending(path: file.deletingPathExtension().lastPathComponent)
        let system = recipe.skipsSystemFiles ? ["--no-mac-metadata", "--exclude", ".DS_Store", "--exclude", "._*"] : []
        let members = sources.flatMap { source in
            let name = source.lastPathComponent
            return ["-C", source.deletingLastPathComponent().path, name.hasPrefix("-") || name.hasPrefix("@") ? "./" + name : name]
        }
        progress?.start(.items, total: count)
        try await finish(tool.run(
            tool.command(ArchiveTool.tape, ["-c", "-v", "-f", tape.path] + system + members, reading: sources, writing: workspace.folder),
            onMessage: { progress?.advance(by: Int64($0.count { $0 == UInt8(ascii: "\n") })) }
        ))
        guard tape != file else { return }
        try await finish(run(
            tool.command(
                tool.sevenZip, ["a", "-y", "-bsp1", "-t\(recipe.format.sevenZipType)", "-mx=\(max(1, recipe.level.rawValue))", file.path, "--", tape.path],
                reading: [], writing: workspace.folder
            ),
            size: FileInspector.fileStatus(of: tape.path)?.size ?? 0, progress: progress
        ))
    }

    private func finish(_ result: ArchiveTool.Output) throws {
        guard result.status != 0 else { return }
        let messages = [
            #/bsdtar: [^\n]*Can't open `(?<path>[^\n]+)'/#, #/errno=(?:1|13) : [^\n]+\n(?<path>[^\n]+)/#, #/bsdtar: (?<path>[^\n]+?): [^\n]*(?:Permission denied|Operation not permitted)/#,
        ]
        if let path = messages.lazy.compactMap({ result.text.firstMatch(of: $0)?.path }).first {
            throw ArchiveError.unreadable((String(path) as NSString).lastPathComponent)
        }
        throw ArchiveError.notCreated
    }

    private static func validate(_ sources: [URL], _ recipe: ArchiveRecipe) throws {
        guard !sources.isEmpty else { throw ArchiveError.nothingSelected }
        if let password = recipe.password { try validate(password, for: recipe.format) }
        var names: Set<String> = []
        for source in sources {
            let name = source.lastPathComponent
            guard FileInspector.exists(source.path) else { throw ArchiveError.unreadable(name) }
            guard names.insert(name.lowercased()).inserted else { throw ArchiveError.duplicateName(name) }
        }
    }

    package static func validate(_ password: String, for format: ArchiveFormat) throws(ArchiveError) {
        guard !password.isEmpty, !password.contains(where: \.isNewline) else { throw .invalidPassword }
        let isAccepted = password.count <= maximumZIPPasswordLength && password.unicodeScalars.allSatisfy { (0x20 ... 0x7E).contains($0.value) }
        guard format != .zip || isAccepted else { throw .invalidZIPPassword }
    }

    private static func measure(_ sources: [URL]) throws -> (size: Int64, count: Int64) {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .fileSizeKey]
        var size: Int64 = 0
        var count: Int64 = 0
        func add(_ url: URL) {
            count += 1
            let values = try? url.resourceValues(forKeys: keys)
            if values?.isRegularFile == true { size += Int64(values?.fileSize ?? 0) }
        }
        for source in sources {
            add(source)
            guard FileInspector.kind(of: source.path) == .directory else { continue }
            let enumerator = FileManager.default.enumerator(at: source, includingPropertiesForKeys: Array(keys))
            while let child = enumerator?.nextObject() as? URL {
                try Task.checkCancellation()
                add(child)
            }
        }
        return (size, count)
    }

    private static func place(_ parts: [URL], in folder: URL) throws -> [URL] {
        guard parts.allSatisfy({ !FileInspector.exists(folder.appending(path: $0.lastPathComponent).path) }) else { throw ArchiveError.notWritable }
        return try parts.map { part in
            let destination = folder.appending(path: part.lastPathComponent)
            do {
                try FileManager.default.moveItem(at: part, to: destination)
            } catch {
                throw ArchiveError.notWritable
            }
            return destination
        }
    }
}
