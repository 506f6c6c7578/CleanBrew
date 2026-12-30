import Foundation
@testable import Nucleus
@testable import NucleusCore
import Testing
import TestSupport

@MainActor
@Suite struct ArchivesModelTests {
    private nonisolated static let sevenZip = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../.build/7zip/7zz").standardizedFileURL
    private nonisolated static let isToolAvailable = FileManager.default.isExecutableFile(atPath: sevenZip.path)

    private let model = ArchivesModel(service: ArchiveService(sevenZip: sevenZip))

    private func waitUntil(_ condition: () -> Bool) async throws {
        for _ in 0 ..< 500 where !condition() { try await Task.sleep(for: .milliseconds(10)) }
        try #require(condition())
    }

    @Test(.enabled(if: isToolAvailable)) func asksForThePasswordAgainThenExtracts() async throws {
        let fixture = try Fixture()
        let file = try fixture.sandbox.makeFile(fixture.sandbox.layout.home.appending(path: "note.txt"))
        let folder = file.deletingLastPathComponent()
        var recipe = ArchiveRecipe(name: "secret", format: .sevenZip)
        recipe.password = "bon"
        await model.create(recipe, from: [file], in: folder, fixture.state)
        let url = try #require(model.result?.url)

        let opening = Task { await model.open([url], fixture.state) }
        try await waitUntil { model.passwordRequest?.isRetry == false }
        model.passwordRequest?.answer("mauvais")
        try await waitUntil { model.passwordRequest?.isRetry == true }
        model.passwordRequest?.answer("bon")
        await opening.value
        let archive = try #require(model.current)

        await model.extract(archive, selection: nil, fixture.state)
        #expect(model.result?.url?.lastPathComponent == "note 2.txt")
        #expect(fixture.state.alert == nil)
        #expect(!model.isWorking && fixture.state.backgroundWork.isEmpty)
        let records = await fixture.state.log.records()
        #expect(records.map(\.category) == [.archives, .archives])
        #expect(records.allSatisfy { $0.status == .succeeded && !$0.matches("bon") })
    }

    @Test(.enabled(if: isToolAvailable)) func givingUpOnThePasswordShowsNoError() async throws {
        let fixture = try Fixture()
        let file = try fixture.sandbox.makeFile(fixture.sandbox.layout.home.appending(path: "note.txt"))
        var recipe = ArchiveRecipe(name: "secret", format: .sevenZip)
        recipe.password = "bon"
        await model.create(recipe, from: [file], in: file.deletingLastPathComponent(), fixture.state)
        let url = try #require(model.result?.url)
        let opening = Task { await model.open([url], fixture.state) }
        try await waitUntil { model.passwordRequest != nil }
        model.stop()
        await opening.value
        #expect(model.archives.isEmpty && fixture.state.alert == nil && !model.isWorking)
    }

    @Test(.enabled(if: isToolAvailable)) func simulationCreatesNothing() async throws {
        let fixture = try Fixture(isDryRun: true)
        let file = try fixture.sandbox.makeFile(fixture.sandbox.layout.home.appending(path: "dossier/note.txt"))
        let folder = file.deletingLastPathComponent()
        await model.create(ArchiveRecipe(name: "a"), from: [file], in: folder, fixture.state)
        #expect(FileInspector.children(of: folder).count == 1)
        let archive = try #require(await ArchiveService(sevenZip: Self.sevenZip).create(ArchiveRecipe(name: "a"), from: [file], in: folder).first)
        await model.open([archive], fixture.state)
        await model.extract(try #require(model.current), selection: nil, fixture.state)
        #expect(FileInspector.children(of: folder).count == 2)
        #expect(await fixture.state.log.records().allSatisfy(\.isSimulation))
    }

    @Test func separatesArchivesFromFilesToCompress() throws {
        let fixture = try Fixture()
        let file = try fixture.sandbox.makeFile(fixture.sandbox.layout.home.appending(path: "note.txt"))
        model.receive([file], fixture.state)
        #expect(model.draft?.sources == [file])
        fixture.state.prepareArchive(of: [file])
        #expect(fixture.state.section == .archives)
        #expect(fixture.state.archives.draft?.sources == [file])
    }
}
