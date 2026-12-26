import Foundation

package struct JournalEntry: Codable, Identifiable, Hashable, Sendable {
    package enum Status: String, Codable, Sendable {
        case trashed
        case removedFromTrash
        case restored
        case uninstalledByHomebrew
        case failed
    }

    package let id: UUID
    package let date: Date
    package let origin: String
    package let sourcePath: String
    package let trashPath: String?
    package let trashInode: UInt64?
    package let scope: String
    package let detail: String?
    package var status: Status

    package init(
        id: UUID = UUID(),
        date: Date = .now,
        origin: String,
        sourcePath: String,
        trashPath: String? = nil,
        trashInode: UInt64? = nil,
        scope: CleaningScope,
        detail: String? = nil,
        status: Status
    ) {
        self.id = id
        self.date = date
        self.origin = origin
        self.sourcePath = sourcePath
        self.trashPath = trashPath
        self.trashInode = trashInode
        self.scope = scope.rawValue
        self.detail = detail
        self.status = status
    }

    package var isRestorable: Bool { status == .trashed && trashPath != nil }

    package var current: JournalEntry {
        guard isRestorable, let trashPath, hasLeftTrash(trashPath) else { return self }
        var entry = self
        entry.status = .removedFromTrash
        return entry
    }

    private func hasLeftTrash(_ trashPath: String) -> Bool {
        guard let fingerprint = FileInspector.fingerprint(of: trashPath) else { return FileInspector.isMissing(trashPath) }
        return trashInode.map { $0 != fingerprint.inode } ?? false
    }
}

package enum JournalError: DescribedError, Sendable {
    case unwritable

    package var message: LocalizedStringResource { "Le journal ne peut pas être écrit : aucune suppression n'a été lancée" }
}

package actor OperationJournal {
    private static let maximumEntries = 5000

    private let fileURL: URL
    private var cached: (entries: [JournalEntry], fingerprint: FileFingerprint?)?

    package init(fileURL: URL) {
        self.fileURL = fileURL
    }

    package static func defaultURL(layout: FileSystemLayout = .system) -> URL {
        layout.userLibrary.appending(path: "Application Support/CleanBrew/journal.json")
    }

    package func entries() -> [JournalEntry] {
        let fingerprint = FileInspector.fingerprint(of: fileURL.path)
        if let cached, cached.fingerprint == fingerprint { return cached.entries }
        let entries = load()
        cached = (entries, FileInspector.fingerprint(of: fileURL.path))
        return entries
    }

    package func currentEntries() -> [JournalEntry] {
        entries().map(\.current)
    }

    package func removeFinishedEntries() throws {
        try update { $0.filter(\.current.isRestorable) }
    }

    package func ensureWritable() throws {
        do { try update { $0 } } catch { throw JournalError.unwritable }
    }

    package func append(_ entry: JournalEntry) throws {
        try update { Array(([entry] + $0).prefix(Self.maximumEntries)) }
    }

    package func updateStatus(of id: JournalEntry.ID, to status: JournalEntry.Status) throws {
        try update { entries in
            guard let index = entries.firstIndex(where: { $0.id == id }) else { return entries }
            var updated = entries
            updated[index].status = status
            return updated
        }
    }

    private func load() -> [JournalEntry] {
        guard FileInspector.exists(fileURL.path) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let data = try? Data(contentsOf: fileURL),
           let entries = try? decoder.decode([JournalEntry].self, from: data) { return entries }
        let backup = fileURL.deletingPathExtension().appendingPathExtension("corrupted-\(UUID().uuidString).json")
        try? FileManager.default.moveItem(at: fileURL, to: backup)
        return []
    }

    private func update(_ transform: ([JournalEntry]) -> [JournalEntry]) throws {
        let directory = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        let lock = open(directory.path, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
        guard lock >= 0 else { throw JournalError.unwritable }
        defer { close(lock) }
        guard flock(lock, LOCK_EX) == 0 else { throw JournalError.unwritable }
        try save(transform(entries()))
    }

    private func save(_ entries: [JournalEntry]) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(entries).write(to: fileURL, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
        cached = (entries, FileInspector.fingerprint(of: fileURL.path))
    }
}
