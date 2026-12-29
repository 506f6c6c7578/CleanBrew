import Foundation
@testable import NucleusCore
import Testing
import TestSupport

@Suite struct PersonalFileTests {
    private static let systemFont = URL(filePath: "/System/Library/Fonts/Supplemental/Arial.ttf")

    private let sandbox: Sandbox
    private let safety: SafetyGuard

    init() throws {
        sandbox = try Sandbox()
        safety = SafetyGuard(layout: sandbox.layout)
    }

    @discardableResult
    private func makeFile(_ path: String, size: Int = 200_000) throws -> URL {
        try sandbox.makeFile(sandbox.layout.home.appending(path: path), contents: Data(repeating: 1, count: size))
    }

    @Test func findsLargePersonalFiles() async throws {
        try makeFile("Downloads/Outil été.dmg", size: 400_000)
        try makeFile("Movies/Voyage/film.mov", size: 300_000)
        try makeFile("Desktop/archive.zip")
        try makeFile("Downloads/petit.dmg", size: 10)
        try makeFile("Downloads/.cache/gros.dmg")
        try makeFile("Downloads/App.app/Contents/gros.bin")
        try makeFile("Desktop/site/node_modules/gros.bin")
        try makeFile("Documents/gros.dmg")
        let target = try makeFile("Autre/gros.dmg")
        try FileManager.default.createSymbolicLink(
            at: sandbox.layout.home.appending(path: "Downloads/lien.dmg"), withDestinationURL: target
        )
        let files = await LargeFileInventory(safety: safety, minimumSize: 100_000).scan()
        #expect(files.map(\.file.url.lastPathComponent) == ["Outil été.dmg", "film.mov", "archive.zip"])
        #expect(files.map(\.kind) == [.installer, .video, .archive])
        #expect(files.allSatisfy { $0.dateAdded != nil })
    }

    @Test(arguments: [
        "Downloads", "Documents/a.dmg", "Library/a.dmg", "Downloads/.cache/a.dmg", "Downloads/../Documents/a.dmg", ".ssh/id",
    ])
    func refusesOtherLocations(path: String) {
        #expect(throws: SafetyViolation.self) {
            try safety.validateLocation(sandbox.layout.home.path + "/" + path, scope: .personalFile)
        }
    }

    @Test func refusesFoldersAndPackageContents() throws {
        let folder = try sandbox.makeDirectory(sandbox.layout.home.appending(path: "Downloads/dossier"))
        let nested = try makeFile("Downloads/App.app/Contents/gros.bin")
        for url in [folder, nested] {
            #expect(throws: SafetyViolation.protectedEntry) { try safety.cleanableFile(at: url, scope: .personalFile) }
        }
    }

    @Test func trashesAndRestoresPersonalFile() async throws {
        let url = try makeFile("Downloads/a.dmg")
        let journal = OperationJournal(fileURL: sandbox.library("journal.json"))
        let cleaner = SafeCleanerService(trash: FolderTrash(directory: sandbox.trashDirectory), journal: journal)
        let file = try safety.cleanableFile(at: url, scope: .personalFile)
        #expect(try await cleaner.clean([file], origin: "Test", safety: safety, dryRun: true).map(\.result) == [.simulated])
        #expect(FileInspector.exists(url.path))
        #expect(try await cleaner.clean([file], origin: "Test", safety: safety, dryRun: false).map(\.result) == [.trashed])
        #expect(!FileInspector.exists(url.path))
        try await cleaner.restore(try #require(await journal.entries().first), safety: safety)
        #expect(FileInspector.exists(url.path))
    }

    @Test func detectsDuplicateFonts() async throws {
        let first = sandbox.library("Fonts/Arial.ttf")
        let second = sandbox.library("Fonts/Copie/Arial copie.ttf")
        let shared = sandbox.sharedLibrary("Fonts/Courier New.ttf")
        for url in [first, second, shared] {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        }
        try FileManager.default.copyItem(at: Self.systemFont, to: first)
        try FileManager.default.copyItem(at: Self.systemFont, to: second)
        try FileManager.default.copyItem(at: Self.systemFont.deletingLastPathComponent().appending(path: "Courier New.ttf"), to: shared)
        try sandbox.makeFile(sandbox.library("Fonts/cassee.ttf"))
        try FileManager.default.createSymbolicLink(at: sandbox.sharedLibrary("Fonts/Systeme.ttf"), withDestinationURL: Self.systemFont)

        let fonts = await FontInventory(safety: safety).scan()
        #expect(Set(fonts.map(\.file.url)) == [first, second, shared])
        #expect(fonts.first { $0.file.url == first }?.duplicates == [second])
        #expect(fonts.first { $0.file.url == shared }?.duplicates == [])
        #expect(fonts.first { $0.file.url == first }?.familyName == "Arial")
        #expect(fonts.allSatisfy { $0.version != nil })
    }

    @Test func refusesOtherFontLocations() {
        for path in ["/System/Library/Fonts/Arial.ttf", sandbox.library("Fonts/notes.txt").path, sandbox.library("Autre/a.ttf").path] {
            #expect(throws: SafetyViolation.self) { try safety.validateLocation(path, scope: .font) }
        }
    }
}
