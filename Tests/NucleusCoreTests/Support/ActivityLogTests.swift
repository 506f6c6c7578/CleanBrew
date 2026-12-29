import Foundation
@testable import NucleusCore
import Testing
import TestSupport

@Suite struct ActivityLogTests {
    private struct Failure: LocalizedError {
        var errorDescription: String? { "panne" }
    }

    private let sandbox: Sandbox
    private let log: ActivityLog

    init() throws {
        sandbox = try Sandbox()
        log = ActivityLog(source: .application, layout: sandbox.layout)
    }

    private var folder: URL { sandbox.layout.dataFolder.appending(path: "Logs") }

    private func onlyRecord() async throws -> LogRecord {
        let records = await ActivityLog(source: .terminal, layout: sandbox.layout).records()
        #expect(records.count == 1)
        return try #require(records.first)
    }

    @Test func keepsEveryLine() async throws {
        let value = await log.record(.homebrew, "upgrade", isSimulation: true) { log in
            for index in 0..<2500 { await log.write("ligne \(index)") }
            return 3
        }
        let record = try await onlyRecord()
        #expect(value == 3)
        #expect(record.entries.map(\.line.text) == (0..<2500).map { "ligne \($0)" })
        #expect(record.category == .homebrew && record.subject == "upgrade" && record.source == .application)
        #expect(record.isSimulation && record.status == .succeeded && record.duration != nil)
    }

    @Test func recordsFailures() async throws {
        await #expect(throws: Failure.self) { try await log.record(.hosts, "test") { _ in throw Failure() } }
        let record = try await onlyRecord()
        #expect(record.status == .failed && record.hasProblem)
        #expect(record.entries.map(\.line) == [LogLine(.problem, "panne")])
    }

    @Test func recordsCancellations() async throws {
        await #expect(throws: CancellationError.self) { try await log.record(.homebrew, "upgrade") { _ in throw CancellationError() } }
        #expect(try await onlyRecord().status == .cancelled)
    }

    @Test func recordsErrorsOutsideOperations() async throws {
        await log.record(Failure(), subject: "Lecture")
        let record = try await onlyRecord()
        #expect(record.category == .error && record.status == .failed && record.subject == "Lecture")
    }

    @Test func showsOperationsWithoutAnEnd() async throws {
        let duringOperation = await log.record(.cleaning, "Caches") { log in
            await log.write("début")
            return await self.log.records()
        }
        #expect(duringOperation.map(\.status) == [.unfinished])
        #expect(duringOperation.first?.entries.map(\.line.text) == ["début"])
        #expect(try await onlyRecord().status == .succeeded)
    }

    @Test func recordsEachCleanedFile() async throws {
        let safety = SafetyGuard(layout: sandbox.layout)
        let journal = OperationJournal(fileURL: OperationJournal.defaultURL(layout: sandbox.layout))
        let cleaner = SafeCleanerService(trash: FailingTrash(), journal: journal)
        let file = try safety.cleanableFile(at: sandbox.makeDirectory(sandbox.library("Caches/com.editeur.app")), scope: .libraryEntry)
        for dryRun in [true, false] {
            _ = try await log.record(.cleaning, "Caches", isSimulation: dryRun) { log in
                try await cleaner.clean([file], origin: "Caches", safety: safety, dryRun: dryRun, log: log)
            }
        }
        let records = await log.records()
        #expect(records.map(\.status) == [.partial, .succeeded])
        #expect(records.map { $0.entries.map(\.line.kind) } == [[.failed], [.simulated]])
        #expect(records.allSatisfy { $0.entries.map(\.line.text) == [file.url.path] })
    }

    @Test func mergesTheApplicationAndTheTerminal() async throws {
        let terminal = ActivityLog(source: .terminal, layout: sandbox.layout)
        await withTaskGroup(of: Void.self) { group in
            for log in [log, terminal] {
                group.addTask {
                    await log.record(.homebrew, "upgrade") { log in for index in 0..<300 { await log.write("\(index)") } }
                }
            }
        }
        let records = await log.records()
        #expect(Set(records.map(\.source)) == [.application, .terminal])
        #expect(records.allSatisfy { $0.entries.map(\.line.text) == (0..<300).map(String.init) })
    }

    @Test func protectsItsFiles() async throws {
        await log.record(.cleaning, "Caches") { _ in }
        let file = try #require(FileInspector.children(of: folder).first)
        func permissions(_ url: URL) throws -> Int? { try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int }
        #expect(try permissions(file) == 0o600)
        #expect(try permissions(folder) == 0o700)
    }

    @Test func neverFollowsALink() async throws {
        await log.record(.cleaning, "Caches") { _ in }
        let file = try #require(FileInspector.children(of: folder).first)
        let target = try sandbox.makeFile(sandbox.library("cible"))
        try FileManager.default.removeItem(at: file)
        try FileManager.default.createSymbolicLink(at: file, withDestinationURL: target)
        await log.record(.cleaning, "Caches") { _ in }
        #expect(try Data(contentsOf: target) == Data("contenu".utf8))
        #expect(await log.records().isEmpty)
    }

    @Test func forgetsOldFilesAndIgnoresDamagedLines() async throws {
        let expired = try sandbox.makeFile(folder.appending(path: "2000-01-01.jsonl"))
        let foreign = try sandbox.makeFile(folder.appending(path: "2000-01-01.txt"))
        await log.record(.cleaning, "Caches") { _ in }
        #expect(!FileInspector.exists(expired.path))
        #expect(FileInspector.exists(foreign.path))

        try sandbox.makeFile(folder.appending(path: "2999-01-01.jsonl"), contents: Data("{\"operation\n\n".utf8))
        #expect(await log.records().count == 1)
        try await log.removeAll()
        #expect(await log.records().isEmpty)
        #expect(FileInspector.exists(foreign.path))
    }

    @Test(arguments: [
        ("HOMEBREW_GITHUB_API_TOKEN=abc123 fin", "abc123"),
        ("password: secret123", "secret123"),
        ("clone https://moi:motdepasse@exemple.fr/depot", "motdepasse"),
        ("clone https://jeton12345@exemple.fr/depot", "jeton12345"),
        ("Authorization: Bearer abcdefgh123", "abcdefgh123"),
        ("Authorization: Basic abcdefgh123", "abcdefgh123"),
        ("jeton ghp_abcdefghijkl0123", "ghp_abcdefghijkl0123"),
    ])
    func neverWritesSecrets(text: String, secret: String) async throws {
        await log.record(.homebrew, text) { await $0.write([LogLine(.failed, text, reason: text)]) }
        let file = try #require(FileInspector.children(of: folder).first)
        #expect(try !String(contentsOf: file, encoding: .utf8).contains(secret))
    }

    @Test(arguments: [
        "/opt/homebrew/Cellar/node@22/22.1.0", "==> Downloading https://ghcr.io/v2/homebrew/core", "PATH=/usr/bin", "Visual Basic Applications", "0.0.0.0 exemple.fr",
    ])
    func keepsOrdinaryText(text: String) {
        #expect(LogLine(.output, text).text == text)
    }

    @Test func hidesTheHomeFolderInReports() async throws {
        let home = sandbox.layout.home.path
        await log.record(.cleaning, home + "/a") { await $0.write("\(home)/Library/b \(home)2/c\n\u{1B}[31mfaux") }
        let text = LogReport.text(of: await log.records(), layout: sandbox.layout)
        #expect(text.contains("~/a") && text.contains("~/Library/b \(home)2/c"))
        #expect(!text.contains(home + "/") && !text.contains("\u{1B}"))
        #expect(text.split(separator: "\n").count == 2)
    }

    @Test func searchesInDetails() async throws {
        await log.record(.homebrew, "upgrade") { await $0.write("Pouring node") }
        let record = try await onlyRecord()
        #expect(record.matches("") && record.matches("NODE") && record.matches("upgr"))
        #expect(!record.matches("python"))
    }
}
