import Foundation
@testable import NucleusCore
import Testing
import TestSupport

@Suite struct ProjectArtifactTests {
    private static let git = URL(filePath: "/usr/bin/git")

    private func inventory(
        _ safety: SafetyGuard,
        git: URL? = Self.git,
        runner: RecordingRunner = RecordingRunner()
    ) -> ProjectArtifactInventory {
        ProjectArtifactInventory(safety: safety, gitExecutable: git, runner: runner)
    }

    @discardableResult
    private func makeProject(_ sandbox: Sandbox, _ path: String, files: [String], artifact: ProjectArtifact) throws -> URL {
        let project = sandbox.layout.home.appending(path: path)
        for file in files { try sandbox.makeFile(project.appending(path: file)) }
        return try sandbox.makeDirectory(project.appending(path: artifact.rawValue))
    }

    @Test func findsRegenerableArtifacts() async throws {
        let sandbox = try Sandbox()
        try makeProject(sandbox, "Mes projets/site", files: ["package.json", "yarn.lock"], artifact: .nodeModules)
        try makeProject(sandbox, "Dev/api", files: [".venv/pyvenv.cfg", "uv.lock"], artifact: .pythonEnvironment)
        try makeProject(sandbox, "Dev/outil", files: ["Cargo.toml", "Cargo.lock", "target/CACHEDIR.TAG"], artifact: .cargoTarget)
        try makeProject(
            sandbox, "Dev/app", files: ["Package.swift", "Package.resolved", ".build/workspace-state.json"], artifact: .swiftBuild
        )
        let items = await inventory(SafetyGuard(layout: sandbox.layout)).scan()
        #expect(Set(items.map(\.projectName)) == ["site", "api", "outil", "app"])
        #expect(items.allSatisfy { $0.lastActivity != nil && $0.size > 0 })
    }

    @Test func ignoresWhatCannotBeRebuilt() async throws {
        let sandbox = try Sandbox()
        try makeProject(sandbox, "Dev/sans-verrou", files: ["package.json"], artifact: .nodeModules)
        try makeProject(sandbox, "Dev/sources", files: ["Cargo.toml", "Cargo.lock"], artifact: .cargoTarget)
        try makeProject(sandbox, "Dev/python", files: [".venv/pyvenv.cfg", "requirements.txt"], artifact: .pythonEnvironment)
        try makeProject(sandbox, "Library/outil", files: ["package.json", "yarn.lock"], artifact: .nodeModules)
        try makeProject(sandbox, ".outil/app", files: ["package.json", "yarn.lock"], artifact: .nodeModules)
        try makeProject(sandbox, "Dev/App.app/Contents", files: ["package.json", "yarn.lock"], artifact: .nodeModules)
        #expect(await inventory(SafetyGuard(layout: sandbox.layout)).scan().isEmpty)
    }

    @Test func reportsOnlyTheOutermostArtifact() async throws {
        let sandbox = try Sandbox()
        let outer = try makeProject(sandbox, "Dev/site", files: ["package.json", "yarn.lock"], artifact: .nodeModules)
        try makeProject(sandbox, "Dev/site/node_modules/lib", files: ["package.json", "yarn.lock"], artifact: .nodeModules)
        #expect(await inventory(SafetyGuard(layout: sandbox.layout)).scan().map(\.file.url.path) == [outer.path])
    }

    @Test func dependenciesDoNotCountAsActivity() async throws {
        let sandbox = try Sandbox()
        let artifact = try makeProject(sandbox, "Dev/site", files: ["package.json", "yarn.lock", "src/a.js"], artifact: .nodeModules)
        let old = Date(timeIntervalSince1970: 1_600_000_000)
        let edited = old.addingTimeInterval(86400)
        let project = artifact.deletingLastPathComponent()
        for (name, date) in [("package.json", old), ("yarn.lock", old), ("src/a.js", edited)] {
            try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: project.appending(path: name).path)
        }
        #expect(await inventory(SafetyGuard(layout: sandbox.layout)).scan().map(\.lastActivity) == [edited])
    }

    @Test func excludesFoldersTrackedByGit() async throws {
        let sandbox = try Sandbox()
        let safety = SafetyGuard(layout: sandbox.layout)
        let artifact = try makeProject(sandbox, "Dev/mono/site", files: ["package.json", "yarn.lock"], artifact: .nodeModules)
        try sandbox.makeDirectory(sandbox.layout.home.appending(path: "Dev/mono/.git"))
        let untracked = RecordingRunner()
        #expect(await inventory(safety, runner: untracked).scan().count == 1)
        #expect(untracked.commands.map(\.arguments) == [[
            "-c", "core.fsmonitor=false", "-C", artifact.deletingLastPathComponent().path, "ls-files", "-z", "--", "node_modules",
        ]])
        let tracked = RecordingRunner { _ in CommandResult(output: Data("node_modules/a\0".utf8)) }
        #expect(await inventory(safety, runner: tracked).scan().isEmpty)
        #expect(await inventory(safety, runner: RecordingRunner { _ in CommandResult(status: 128) }).scan().isEmpty)
        #expect(await inventory(safety, git: nil).scan().isEmpty)
        let file = try safety.cleanableFile(at: artifact, scope: .projectArtifact)
        #expect(await inventory(safety, runner: tracked).trackedFiles(among: [file]) == [file])
    }

    @Test(arguments: [
        "node_modules", "Dev", "Dev/site", "Dev/site/src", "Dev/site/.git", "Library/site/node_modules", ".npm/site/node_modules",
        "Dev/.cache/node_modules", "Dev/node_modules/lib/node_modules", "Dev/../Library/node_modules",
    ])
    func refusesEverythingElse(path: String) throws {
        let layout = try Sandbox().layout
        #expect(throws: SafetyViolation.self) {
            try SafetyGuard(layout: layout).validateLocation(layout.home.path + "/" + path, scope: .projectArtifact)
        }
    }

    @Test func respectsLinksAndExclusions() async throws {
        let sandbox = try Sandbox()
        let target = try sandbox.makeDirectory(sandbox.layout.home.appending(path: "Dev/important"))
        let project = sandbox.layout.home.appending(path: "Dev/lien")
        for file in ["package.json", "yarn.lock"] { try sandbox.makeFile(project.appending(path: file)) }
        try FileManager.default.createSymbolicLink(at: project.appending(path: "node_modules"), withDestinationURL: target)
        try makeProject(sandbox, "Dev/exclu", files: ["package.json", "yarn.lock"], artifact: .nodeModules)
        let exclusion = try #require(ExclusionRule("~/Dev/exclu"))
        #expect(await inventory(SafetyGuard(layout: sandbox.layout, exclusions: [exclusion])).scan().isEmpty)
    }

    @Test func checksAgainBeforeCleaningAndRestores() async throws {
        let sandbox = try Sandbox()
        let safety = SafetyGuard(layout: sandbox.layout)
        let artifact = try makeProject(sandbox, "Dev/site", files: ["package.json", "yarn.lock"], artifact: .nodeModules)
        let lockfile = artifact.deletingLastPathComponent().appending(path: "yarn.lock")
        let journal = OperationJournal(fileURL: sandbox.library("Application Support/Nucleus/journal.json"))
        let cleaner = SafeCleanerService(trash: FolderTrash(directory: sandbox.trashDirectory), journal: journal)
        let files = await inventory(safety).scan().map(\.file)

        #expect(try await cleaner.clean(files, origin: "Projets", safety: safety, dryRun: true).map(\.result) == [.simulated])
        try FileManager.default.removeItem(at: lockfile)
        #expect(try await cleaner.clean(files, origin: "Projets", safety: safety, dryRun: false).first?.problem != nil)
        #expect(FileInspector.exists(artifact.path))

        try sandbox.makeFile(lockfile)
        #expect(try await cleaner.clean(files, origin: "Projets", safety: safety, dryRun: false).map(\.result) == [.trashed])
        #expect(!FileInspector.exists(artifact.path))
        try await cleaner.restore(try #require(await journal.entries().first), safety: safety)
        #expect(FileInspector.exists(artifact.path))
    }
}
