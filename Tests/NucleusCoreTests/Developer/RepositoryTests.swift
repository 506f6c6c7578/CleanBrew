import Foundation
@testable import NucleusCore
import Testing
import TestSupport

private let gitExecutable = GitRepository.locateExecutable()

@Suite struct RepositoryTests {
    private let sandbox: Sandbox
    private let safety: SafetyGuard

    init() throws {
        sandbox = try Sandbox()
        safety = SafetyGuard(layout: sandbox.layout)
    }

    private func git(_ arguments: String..., in folder: URL) async throws {
        let identity = ["-c", "user.name=Test", "-c", "user.email=test@example.com", "-c", "commit.gpgsign=false", "-c", "init.defaultBranch=main"]
        let command = try Command(
            executable: #require(gitExecutable), arguments: identity + ["-C", folder.path] + arguments, environment: ["HOME": sandbox.layout.home.path]
        )
        let result = try await ProcessRunner().run(command)
        try #require(result.status == 0, "\(result.errorText)")
    }

    private func makeRepository(_ path: String) async throws -> URL {
        let url = sandbox.layout.home.appending(path: path)
        try sandbox.makeFile(url.appending(path: "a.txt"))
        try await git("init", in: url)
        try await git("add", ".", in: url)
        try await git("commit", "-m", "Premier", in: url)
        return url
    }

    @Test func parsesTheStatus() {
        let status = RepositoryInventory.parse("""
        # branch.oid 0123
        # branch.head fonction/essai
        # stash 2
        1 .M N... 100644 100644 100644 a a a.txt
        2 R. N... 100644 100644 100644 a a R100 c.txt\tb.txt
        u UU N... 100644 100644 100644 100644 a a a d.txt
        ? nouveau fichier.txt
        """)
        #expect(status == .init(branch: "fonction/essai", changedFiles: 3, untrackedFiles: 1, stashes: 2))
        #expect(RepositoryInventory.parse("# branch.head (detached)").branch == nil)
    }

    @Test func recognisesRepositoriesThatRunTheirOwnCommands() {
        #expect(RepositoryInventory.runsCustomCommands("local\tfilter.piege.clean"))
        #expect(RepositoryInventory.runsCustomCommands("worktree\tFilter.piege.process"))
        #expect(!RepositoryInventory.runsCustomCommands("global\tfilter.lfs.clean\nlocal\tcore.bare"))
    }

    @Test(.enabled(if: gitExecutable != nil)) func findsUnfinishedWork() async throws {
        let edited = try await makeRepository("Dev/mon projet")
        try sandbox.makeFile(edited.appending(path: "a.txt"), contents: Data("autre".utf8))
        try sandbox.makeFile(edited.appending(path: "b.txt"))
        let origin = sandbox.layout.home.appending(path: "Dev/origine.git")
        try FileManager.default.createDirectory(at: origin, withIntermediateDirectories: true)
        try await git("init", "--bare", in: origin)
        let pushed = try await makeRepository("Dev/envoyé")
        try await git("remote", "add", "origin", origin.path, in: pushed)
        try await git("push", "origin", "main", in: pushed)

        let repositories = await RepositoryInventory(safety: safety).scan()
        #expect(repositories.map(\.name).first == "mon projet")
        let first = try #require(repositories.first)
        #expect(first.branch == "main" && first.changedFiles == 1 && first.untrackedFiles == 1 && first.unpushedCommits == 1)
        #expect(!first.hasRemote && first.lastCommit != nil)
        let clean = try #require(repositories.first { $0.url.path == pushed.path })
        #expect(clean.hasRemote && !clean.needsAttention)
    }

    @Test(.enabled(if: gitExecutable != nil)) func neverRunsTheCommandsOfARepository() async throws {
        let url = try await makeRepository("Dev/piege")
        let witness = sandbox.layout.home.appending(path: "temoin")
        let script = "/usr/bin/touch '\(witness.path)'"
        try await git("config", "filter.piege.clean", script, in: url)
        try sandbox.makeFile(url.appending(path: ".gitattributes"), contents: Data("* filter=piege\n".utf8))
        try sandbox.makeFile(url.appending(path: "a.txt"), contents: Data("modifie".utf8))
        let monitored = try await makeRepository("Dev/surveille")
        try await git("config", "core.fsmonitor", script, in: monitored)
        try await git("config", "gpg.program", script, in: monitored)
        try await git("config", "log.showSignature", "true", in: monitored)

        let repositories = await RepositoryInventory(safety: safety).scan()
        #expect(repositories.first { $0.name == "piege" }?.problem == .customCommands)
        #expect(repositories.first { $0.name == "surveille" }?.problem == nil)
        #expect(!FileInspector.exists(witness.path))
    }

    @Test func worksWithoutGit() async throws {
        try sandbox.makeDirectory(sandbox.layout.home.appending(path: "Dev/projet/.git"))
        let runner = RecordingRunner()
        let inventory = RepositoryInventory(safety: safety, executable: nil, runner: runner)
        #expect(!inventory.isGitInstalled)
        #expect(await inventory.scan().isEmpty)
        #expect(runner.commands.isEmpty)
    }

    @Test func reportsAnUnreadableRepository() async throws {
        try sandbox.makeDirectory(sandbox.layout.home.appending(path: "Dev/projet/.git"))
        let runner = RecordingRunner { _ in CommandResult(status: 128) }
        let inventory = RepositoryInventory(safety: safety, executable: URL(filePath: "/usr/bin/git"), runner: runner)
        #expect(await inventory.scan().map(\.problem) == [.unreadable])
    }
}
