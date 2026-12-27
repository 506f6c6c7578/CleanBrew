import Foundation

private struct LogEvent: Codable, Sendable {
    enum Content: Codable, Sendable {
        case started(source: LogRecord.Source, category: LogCategory, subject: String, isSimulation: Bool)
        case wrote(LogLine)
        case finished(LogRecord.Status)
    }

    let operation: UUID
    let date: Date
    let content: Content
}

package struct LogOperation: Sendable {
    fileprivate let id: UUID
    fileprivate let file: URL
    fileprivate let log: ActivityLog

    package func write(_ text: String) async {
        await write([LogLine(.output, text)])
    }

    package func write(_ outcomes: [CleaningOutcome]) async {
        await write(outcomes.map(LogLine.init))
    }

    package func write(_ lines: [LogLine]) async {
        await log.append(lines.map(LogEvent.Content.wrote), to: self)
    }
}

package actor ActivityLog {
    private struct ReadFile {
        let size: Int64
        let modification: Date
        let records: [LogRecord]
    }

    package static let retentionDays = 90
    private static let fileExtension = "jsonl"

    private let source: LogRecord.Source
    private let folder: URL
    private var readFiles: [URL: ReadFile] = [:]

    package init(source: LogRecord.Source, layout: FileSystemLayout = .system) {
        self.source = source
        folder = layout.dataFolder.appending(path: "Logs")
    }

    package func record<Output>(
        _ category: LogCategory,
        _ subject: String,
        isSimulation: Bool = false,
        isolation: isolated (any Actor)? = #isolation,
        _ body: (LogOperation) async throws -> Output
    ) async rethrows -> Output {
        let operation = await begin(category, subject, isSimulation: isSimulation)
        do {
            let output = try await body(operation)
            await finish(operation, .succeeded)
            return output
        } catch is CancellationError {
            await finish(operation, .cancelled)
            throw CancellationError()
        } catch {
            await finish(operation, .failed, message: error.localizedDescription)
            throw error
        }
    }

    package func record(_ error: any Error, subject: String) {
        finish(begin(.error, subject, isSimulation: false), .failed, message: error.localizedDescription)
    }

    package func records() -> [LogRecord] {
        let files = files()
        readFiles = readFiles.filter { files.contains($0.key) }
        return files.flatMap(records).sorted { $0.date > $1.date }
    }

    package func removeAll() throws {
        for file in files() { try FileManager.default.removeItem(at: file) }
        readFiles = [:]
    }

    fileprivate func append(_ contents: [LogEvent.Content], to operation: LogOperation) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        encoder.outputFormatting = .withoutEscapingSlashes
        let lines = contents.compactMap { try? encoder.encode(LogEvent(operation: operation.id, date: .now, content: $0)) }
        write(lines.reduce(into: Data()) { $0 += $1 + Data("\n".utf8) }, to: operation.file)
    }

    private func begin(_ category: LogCategory, _ subject: String, isSimulation: Bool) -> LogOperation {
        let file = folder.appending(path: Self.fileName(for: .now))
        if !FileInspector.exists(file.path) { removeExpiredFiles() }
        let operation = LogOperation(id: UUID(), file: file, log: self)
        let subject = LogRedactor.maskingSecrets(in: subject)
        append([.started(source: source, category: category, subject: subject, isSimulation: isSimulation)], to: operation)
        return operation
    }

    private func finish(_ operation: LogOperation, _ status: LogRecord.Status, message: String? = nil) {
        append((message.map { [.wrote(LogLine(.problem, $0))] } ?? []) + [.finished(status)], to: operation)
    }

    private func write(_ data: Data, to file: URL) {
        guard !data.isEmpty else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let descriptor = open(file.path, O_WRONLY | O_APPEND | O_CREAT | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard descriptor >= 0 else { return }
        try? FileHandle(fileDescriptor: descriptor, closeOnDealloc: true).write(contentsOf: data)
    }

    private func records(in file: URL) -> [LogRecord] {
        guard let status = FileInspector.fileStatus(of: file.path), status.kind == .regularFile else { return [] }
        if let known = readFiles[file], known.size == status.size, known.modification == status.modification { return known.records }
        guard let data = try? Data(contentsOf: file, options: .mappedIfSafe) else { return [] }
        let records = Self.records(from: data)
        readFiles[file] = ReadFile(size: status.size, modification: status.modification, records: records)
        return records
    }

    private static func records(from data: Data) -> [LogRecord] {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        var records: [UUID: LogRecord] = [:]
        for line in data.split(separator: UInt8(ascii: "\n")) {
            guard let event = try? decoder.decode(LogEvent.self, from: line) else { continue }
            switch event.content {
            case let .started(source, category, subject, isSimulation):
                records[event.operation] = LogRecord(
                    id: event.operation, date: event.date, source: source, category: category, subject: subject, isSimulation: isSimulation
                )
            case let .wrote(line):
                records[event.operation]?.entries.append(LogRecord.Entry(date: event.date, line: line))
            case let .finished(status):
                let hasProblem = records[event.operation]?.entries.contains(where: \.line.isProblem) == true
                records[event.operation]?.status = status == .succeeded && hasProblem ? .partial : status
                records[event.operation]?.endDate = event.date
            }
        }
        return Array(records.values)
    }

    private func files() -> [URL] {
        FileInspector.children(of: folder).filter { $0.pathExtension == Self.fileExtension }
    }

    private func removeExpiredFiles() {
        guard let limit = Calendar.current.date(byAdding: .day, value: -Self.retentionDays, to: .now) else { return }
        for file in files() where file.lastPathComponent < Self.fileName(for: limit) {
            try? FileManager.default.removeItem(at: file)
        }
    }

    private static func fileName(for date: Date) -> String {
        "\(date.formatted(.iso8601.year().month().day())).\(fileExtension)"
    }
}
