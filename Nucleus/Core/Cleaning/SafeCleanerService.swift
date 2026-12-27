import Foundation

package struct CleaningOutcome: Identifiable, Hashable, Sendable {
    package enum Result: Hashable, Sendable {
        case trashed
        case simulated
        case alreadyRemoved
        case refused(String)
        case failed(String)
    }

    package let url: URL
    package let result: Result

    package var id: String { url.path }

    package init(url: URL, result: Result) {
        self.url = url
        self.result = result
    }

    package var problem: String? {
        switch result {
        case let .refused(reason), let .failed(reason): reason
        case .trashed, .simulated, .alreadyRemoved: nil
        }
    }
}

package enum RestoreError: DescribedError, Sendable {
    case notRestorable
    case missingFromTrash
    case destinationOccupied

    package var message: LocalizedStringResource {
        switch self {
        case .notRestorable: "Cette opération ne peut pas être restaurée"
        case .missingFromTrash: "L'élément n'est plus dans la Corbeille, ou l'accès complet au disque manque"
        case .destinationOccupied: "Un élément existe déjà à l'emplacement d'origine"
        }
    }
}

package actor SafeCleanerService {
    private let trash: any Trashing
    private let journal: OperationJournal

    package init(trash: any Trashing, journal: OperationJournal) {
        self.trash = trash
        self.journal = journal
    }

    package func clean(
        _ files: [CleanableFile],
        origin: String,
        safety: SafetyGuard,
        dryRun: Bool,
        progress: WorkProgress? = nil,
        log: LogOperation? = nil
    ) async throws -> [CleaningOutcome] {
        if !dryRun { try await journal.ensureWritable() }
        var outcomes: [CleaningOutcome] = []
        var protectedFiles: [CleanableFile] = []
        let files = Self.removingNested(files)
        progress?.start(.items, total: Int64(files.count))
        for file in files {
            try Task.checkCancellation()
            if let result = await clean(file, origin: origin, safety: safety, dryRun: dryRun) {
                let outcome = CleaningOutcome(url: file.url, result: result)
                await log?.write([outcome])
                outcomes.append(outcome)
                progress?.advance()
            } else {
                protectedFiles.append(file)
            }
        }
        let protectedOutcomes = await cleanAsAdministrator(protectedFiles, origin: origin)
        await log?.write(protectedOutcomes)
        return outcomes + protectedOutcomes
    }

    package func restore(_ entry: JournalEntry, safety: SafetyGuard) async throws {
        guard entry.isRestorable, let trashPath = entry.trashPath, let scope = CleaningScope(rawValue: entry.scope) else {
            throw RestoreError.notRestorable
        }
        try safety.validateLocation(entry.sourcePath, scope: scope)
        guard Self.isInsideTrash(trashPath, layout: safety.layout) else { throw RestoreError.notRestorable }
        guard FileInspector.exists(trashPath), entry.current.isRestorable else { throw RestoreError.missingFromTrash }
        guard !FileInspector.exists(entry.sourcePath) else { throw RestoreError.destinationOccupied }

        let parent = URL(filePath: entry.sourcePath).deletingLastPathComponent()
        guard FileInspector.canonicalPath(parent.path)?.caseInsensitiveCompare(parent.path) == .orderedSame else {
            throw SafetyViolation.redirectedPath
        }
        try await trash.restore(URL(filePath: trashPath), to: URL(filePath: entry.sourcePath))
        try await journal.updateStatus(of: entry.id, to: .restored)
    }

    private func clean(_ file: CleanableFile, origin: String, safety: SafetyGuard, dryRun: Bool) async -> CleaningOutcome.Result? {
        do {
            try safety.validate(file)
        } catch {
            return error == .missing ? .alreadyRemoved : .refused(error.localizedDescription)
        }
        guard !dryRun else { return .simulated }

        do {
            return await record(.success(try await trash.trash(file.url)), for: file, origin: origin)
        } catch TrashError.requiresAdministrator {
            return nil
        } catch {
            return await record(.failure(error), for: file, origin: origin)
        }
    }

    private func cleanAsAdministrator(_ files: [CleanableFile], origin: String) async -> [CleaningOutcome] {
        guard !files.isEmpty else { return [] }
        let results = await trash.trashAsAdministrator(files.map(\.url))
        var outcomes: [CleaningOutcome] = []
        for file in files {
            let result = results[file.url] ?? .failure(TrashError.notMoved)
            let outcome = await record(result.map { $0 }, for: file, origin: origin)
            outcomes.append(CleaningOutcome(url: file.url, result: outcome))
        }
        return outcomes
    }

    private func record(
        _ destination: Result<URL?, any Error>,
        for file: CleanableFile,
        origin: String
    ) async -> CleaningOutcome.Result {
        switch destination {
        case let .success(url):
            let isLogged = await addToJournal(file, origin: origin, destination: url, status: .trashed)
            return isLogged ? .trashed : .failed(String(localized: "Déplacé dans la Corbeille, mais absent du journal"))
        case let .failure(error):
            let message = error.localizedDescription
            await addToJournal(file, origin: origin, detail: message, status: .failed)
            return .failed(message)
        }
    }

    @discardableResult
    private func addToJournal(
        _ file: CleanableFile,
        origin: String,
        destination: URL? = nil,
        detail: String? = nil,
        status: JournalEntry.Status
    ) async -> Bool {
        let entry = JournalEntry(
            origin: origin,
            sourcePath: file.url.path,
            trashPath: destination?.path,
            trashInode: destination.map { _ in file.fingerprint.inode },
            scope: file.scope,
            detail: detail,
            status: status
        )
        return (try? await journal.append(entry)) != nil
    }

    package static func removingNested(_ files: [CleanableFile]) -> [CleanableFile] {
        files.sorted { $0.url.path.count < $1.url.path.count }.reduce(into: []) { kept, file in
            let isCovered = kept.contains {
                $0.url.path.caseInsensitiveCompare(file.url.path) == .orderedSame
                    || FileInspector.isPath(file.url.path, inside: $0.url.path)
            }
            if !isCovered { kept.append(file) }
        }
    }

    private static func isInsideTrash(_ path: String, layout: FileSystemLayout) -> Bool {
        guard let canonical = FileInspector.canonicalPath((path as NSString).deletingLastPathComponent) else { return false }
        let isVolumeTrash = canonical.hasPrefix("/Volumes/") && canonical.split(separator: "/").contains(".Trashes")
        return canonical == layout.trash.path || FileInspector.isPath(canonical, inside: layout.trash.path) || isVolumeTrash
    }
}
