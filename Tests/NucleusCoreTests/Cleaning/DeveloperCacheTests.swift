import Foundation
@testable import NucleusCore
import Testing
import TestSupport

@Suite struct DeveloperCacheTests {
    @Test func findsKnownCachesOnly() async throws {
        let sandbox = try Sandbox()
        for cache in [DeveloperCache.npm, .xcodeDerivedData, .cargoArchives] {
            try sandbox.makeDirectory(sandbox.layout.url(of: cache))
        }
        try sandbox.makeDirectory(sandbox.library("Developer/Xcode/Archives"))
        let items = await DeveloperCacheInventory(safety: SafetyGuard(layout: sandbox.layout)).scan()
        #expect(Set(items.map(\.cache)) == [.npm, .xcodeDerivedData, .cargoArchives])
    }

    @Test(arguments: [
        ".npm", ".npm/_cacache/index", ".cargo", ".cargo/registry", ".cargo/bin", "Library/Developer", "Library/Developer/Xcode",
        "Library/Developer/Xcode/Archives", "Projets/app", ".npm/../.ssh", ".gradle",
    ])
    func refusesEverythingElse(path: String) throws {
        let layout = try Sandbox().layout
        #expect(throws: SafetyViolation.self) {
            try SafetyGuard(layout: layout).validateLocation(layout.home.path + "/" + path, scope: .developerCache)
        }
    }

    @Test func respectsLinksAndExclusions() async throws {
        let sandbox = try Sandbox()
        let target = try sandbox.makeDirectory(sandbox.layout.home.appending(path: "Projets/important"))
        let npm = sandbox.layout.url(of: .npm)
        try FileManager.default.createDirectory(at: npm.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: npm, withDestinationURL: target)
        try sandbox.makeDirectory(sandbox.layout.url(of: .pip))
        let exclusion = try #require(ExclusionRule("~/Library/Caches/pip"))
        #expect(await DeveloperCacheInventory(safety: SafetyGuard(layout: sandbox.layout, exclusions: [exclusion])).scan().isEmpty)
    }

    @Test func cleansAndRestores() async throws {
        let sandbox = try Sandbox()
        let safety = SafetyGuard(layout: sandbox.layout)
        let npm = try sandbox.makeDirectory(sandbox.layout.url(of: .npm))
        let journal = OperationJournal(fileURL: sandbox.library("Application Support/Nucleus/journal.json"))
        let cleaner = SafeCleanerService(trash: FolderTrash(directory: sandbox.trashDirectory), journal: journal)
        let files = await DeveloperCacheInventory(safety: safety).scan().map(\.file)
        _ = try await cleaner.clean(files, origin: "Développement", safety: safety, dryRun: true)
        #expect(FileInspector.exists(npm.path))
        #expect(try await cleaner.clean(files, origin: "Développement", safety: safety, dryRun: false).map(\.result) == [.trashed])
        #expect(!FileInspector.exists(npm.path))
        try await cleaner.restore(try #require(await journal.entries().first), safety: safety)
        #expect(FileInspector.exists(npm.path))
    }

    @Test func neverPrunesDockerData() async throws {
        let runner = RecordingRunner()
        let docker = ContainerService(engine: .docker, executable: URL(filePath: "/usr/local/bin/docker"), runner: runner)
        for resource in [ContainerResource.volumes, .containers] {
            await #expect(throws: ContainerError.self) { try await docker.prune(resource, dryRun: false) { _ in } }
        }
        try await docker.prune(.images, dryRun: true) { _ in }
        #expect(runner.commands.isEmpty)
        try await docker.prune(.images, dryRun: false) { _ in }
        #expect(runner.commands.map(\.arguments) == [["image", "prune", "--all", "--force"]])
    }

    @Test func parsesDockerUsage() {
        let output = """
        {"Active":"1","Reclaimable":"1.2GB (80%)","Size":"1.5GB","TotalCount":"5","Type":"Images"}
        {"Active":"0","Reclaimable":"3GB","Size":"3GB","TotalCount":"9","Type":"Build Cache"}
        {"Type":"Inconnu","Size":"1B","Reclaimable":"1B"}
        """
        let usage = ContainerService.parseUsage(Data(output.utf8))
        #expect(usage.map(\.resource) == [.images, .buildCache])
        #expect(usage.first?.reclaimable == "1.2GB (80%)")
    }
}
