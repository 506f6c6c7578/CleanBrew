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

    private var store: EntryStore<JournalEntry>

    package init(fileURL: URL) {
        store = EntryStore(fileURL: fileURL, maximumEntries: Self.maximumEntries)
    }

    package static func defaultURL(layout: FileSystemLayout = .system) -> URL {
        layout.dataFolder.appending(path: "journal.json")
    }

    package func entries() -> [JournalEntry] {
        store.entries()
    }

    package func currentEntries() -> [JournalEntry] {
        entries().map(\.current)
    }

    package func removeFinishedEntries() throws {
        try store.update { $0.filter(\.current.isRestorable) }
    }

    package func ensureWritable() throws {
        do { try store.update { $0 } } catch { throw JournalError.unwritable }
    }

    package func append(_ entry: JournalEntry) throws {
        try store.insert(entry)
    }

    package func updateStatus(of id: JournalEntry.ID, to status: JournalEntry.Status) throws {
        try store.update { entries in
            guard let index = entries.firstIndex(where: { $0.id == id }) else { return entries }
            var updated = entries
            updated[index].status = status
            return updated
        }
    }
}
