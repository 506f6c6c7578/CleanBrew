import Foundation

struct EntryStore<Entry: Codable & Sendable>: Sendable {
    private let fileURL: URL
    private let maximumEntries: Int
    private var cached: (entries: [Entry], fingerprint: FileFingerprint?)?

    init(fileURL: URL, maximumEntries: Int) {
        self.fileURL = fileURL
        self.maximumEntries = maximumEntries
    }

    mutating func entries() -> [Entry] {
        let fingerprint = FileInspector.fingerprint(of: fileURL.path)
        if let cached, cached.fingerprint == fingerprint { return cached.entries }
        let entries = load()
        cached = (entries, FileInspector.fingerprint(of: fileURL.path))
        return entries
    }

    mutating func insert(_ entry: Entry) throws {
        try update { [entry] + $0 }
    }

    mutating func update(_ transform: ([Entry]) -> [Entry]) throws {
        let directory = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        let lock = open(directory.path, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
        guard lock >= 0 else { throw CocoaError(.fileWriteUnknown) }
        defer { close(lock) }
        guard flock(lock, LOCK_EX) == 0 else { throw CocoaError(.fileWriteUnknown) }
        try save(Array(transform(entries()).prefix(maximumEntries)))
    }

    private func load() -> [Entry] {
        guard FileInspector.exists(fileURL.path) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let data = try? Data(contentsOf: fileURL),
           let entries = try? decoder.decode([Entry].self, from: data) { return entries }
        let backup = fileURL.deletingPathExtension().appendingPathExtension("corrupted-\(UUID().uuidString).json")
        try? FileManager.default.moveItem(at: fileURL, to: backup)
        return []
    }

    private mutating func save(_ entries: [Entry]) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(entries).write(to: fileURL, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
        cached = (entries, FileInspector.fingerprint(of: fileURL.path))
    }
}
