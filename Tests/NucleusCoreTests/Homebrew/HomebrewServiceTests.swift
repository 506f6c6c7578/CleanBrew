import Foundation
@testable import NucleusCore
import Testing
import TestSupport

@Suite struct HomebrewServiceTests {
    private static let brew = URL(filePath: "/opt/homebrew/bin/brew")
    private static let json = """
    {"formulae": [{"name": "git", "full_name": "git", "desc": "VCS", "homepage": "https://git-scm.com",
      "versions": {"stable": "2.50.0"}, "revision": 1, "outdated": true, "pinned": false,
      "dependencies": ["pcre2"], "installed": [{"version": "2.49.0", "installed_on_request": true,
      "runtime_dependencies": [{"full_name": "pcre2"}, {"full_name": "gettext"}]}]}],
     "casks": [{"token": "editor", "full_token": "acme/tap/editor", "name": ["Editor"], "homepage": "file:///etc/passwd",
      "version": "2.0", "installed": "1.0", "outdated": true, "artifacts": [
        {"uninstall": [{"quit": "com.acme.editor", "delete": "/Library/Acme/x"}]},
        {"app": ["Editor.app"], "target": "/Applications/Editor.app"},
        {"zap": [{"trash": ["~/.editor", "~/Library/Caches/com.acme.editor"], "rmdir": "~/Library/Acme"}]},
        {"binary": ["/x", {"target": "y"}]}, {"postflight": null}]},
      {"token": "legacy", "name": ["Legacy"], "version": "1", "installed": "1",
       "artifacts": [{"app": ["Dossier/Old.app", {"target": "New.app"}]}]},
      {"token": "absent", "name": [], "version": "1", "installed": null}]}
    """

    private func service(_ runner: RecordingRunner) -> HomebrewService {
        HomebrewService(executable: Self.brew, runner: runner)
    }

    @Test func parsesInventory() async throws {
        let runner = RecordingRunner { _ in CommandResult(output: Data(Self.json.utf8)) }
        let inventory = try await service(runner).inventory()
        let git = try #require(inventory.formulae.first)
        #expect(git.latestVersion == "2.50.0_1")
        #expect(git.dependencies == ["pcre2", "gettext"])
        #expect(inventory.casks.map(\.token) == ["acme/tap/editor", "legacy"])
        let editor = inventory.casks[0]
        #expect(editor.applicationPaths == ["/Applications/Editor.app"])
        #expect(editor.bundleIdentifiers == ["com.acme.editor"])
        #expect(Set(editor.residualPaths) == ["/Library/Acme/x", "~/.editor", "~/Library/Caches/com.acme.editor"])
        #expect(editor.homepage == nil)
        #expect(inventory.casks[1].applicationPaths == ["/Applications/New.app"])
        #expect(inventory.outdated.count == 2)
        #expect(runner.commands.first?.arguments == ["info", "--json=v2", "--installed"])
    }

    @Test func findsPasswordPromptOutsideLocalizedFolders() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "Nucleus-\(UUID().uuidString)/Test.app")
        defer { try? FileManager.default.removeItem(at: root.deletingLastPathComponent()) }
        let resources = root.appending(path: "Contents/Resources")
        for language in ["fr", "en"] {
            try FileManager.default.createDirectory(at: resources.appending(path: "\(language).lproj"), withIntermediateDirectories: true)
            for folder in ["", "\(language).lproj/"] {
                try Data().write(to: resources.appending(path: "\(folder)askpass-\(language).sh"))
            }
        }
        let bundle = try #require(Bundle(url: root))
        let script = try #require(HomebrewService.locateAskpass(in: bundle))
        #expect(script.deletingLastPathComponent().lastPathComponent == "Resources")
        #expect(HomebrewService.locateAskpass(in: Bundle(for: RecordingRunner.self)) == nil)
    }

    @Test func rejectsUnreadableOutput() async {
        let runner = RecordingRunner { _ in CommandResult(output: Data("<html>".utf8)) }
        await #expect(throws: HomebrewError.unreadableOutput) { try await service(runner).inventory() }
    }

    @Test(arguments: ["--force", "git; rm -rf ~", "../x", "a b", "", "a/b/c/d", "git\n"])
    func rejectsUnsafeTokens(token: String) async {
        let runner = RecordingRunner()
        let package = BrewPackage(kind: .cask, token: token, name: token, installedVersion: "1", latestVersion: "1")
        await #expect(throws: HomebrewError.invalidToken) {
            try await service(runner).perform(.uninstall(package, zap: false, force: false)) { _ in }
        }
        #expect(runner.commands.isEmpty)
    }

    @Test func buildsArguments() throws {
        let cask = BrewPackage(kind: .cask, token: "acme/tap/editor", name: "Editor", installedVersion: "1", latestVersion: "1")
        #expect(try BrewAction.uninstall(cask, zap: true, force: false).arguments(dryRun: false)
            == ["uninstall", "--cask", "--zap", "acme/tap/editor"])
        #expect(try BrewAction.uninstall(cask, zap: false, force: false).arguments(dryRun: true)
            == ["uninstall", "--dry-run", "--cask", "acme/tap/editor"])
        #expect(try BrewAction.cleanup.arguments(dryRun: false) == ["cleanup", "--prune=all"])
    }

    @Test func dryRunNeverStartsUnsupportedCommands() async throws {
        let runner = RecordingRunner()
        try await service(runner).perform(.service(.stop, name: "redis"), dryRun: true) { _ in }
        try await service(runner).perform(.update, dryRun: true) { _ in }
        #expect(runner.commands.isEmpty)
    }

    @Test func toleratesDoctorWarningsOnly() async throws {
        let runner = RecordingRunner { _ in CommandResult(status: 1) }
        try await service(runner).perform(.doctor) { _ in }
        await #expect(throws: HomebrewError.self) { try await service(runner).perform(.cleanup) { _ in } }
    }

    @Test func readsTheDateOfTheLastUpdate() async throws {
        let sandbox = try Sandbox()
        let cache = sandbox.library("Caches/Homebrew")
        let service = HomebrewService(executable: Self.brew, runner: RecordingRunner(), cache: cache)
        #expect(await service.lastUpdate() == nil)
        let files = ["api/formula.jws.json": 100.0, "api/internal/packages.arm64_test.jws.json": 200, "api/cask_names.txt": 300]
        for (path, date) in files {
            let file = try sandbox.makeFile(cache.appending(path: path))
            try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceReferenceDate: date)], ofItemAtPath: file.path)
        }
        #expect(await service.lastUpdate() == Date(timeIntervalSinceReferenceDate: 200))
        #expect(await HomebrewService(executable: nil, runner: RecordingRunner(), cache: cache).lastUpdate() == nil)
    }

    @Test func reportsMissingInstallation() async {
        let service = HomebrewService(executable: nil, runner: RecordingRunner())
        await #expect(throws: HomebrewError.notInstalled) { try await service.inventory() }
    }
}

@Suite struct ProcessRunnerTests {
    private func shell(_ script: String) -> Command {
        Command(executable: URL(filePath: "/bin/sh"), arguments: ["-c", script])
    }

    @Test func capturesBothStreamsWithoutBlocking() async throws {
        let script = "i=0; while [ $i -lt 4000 ]; do echo 0123456789012345678901234567890123456789; echo erreur >&2; i=$((i+1)); done; exit 3"
        let result = try await ProcessRunner().run(shell(script))
        #expect(result.output.count == 4000 * 41)
        #expect(result.error.count == 4000 * 7)
        #expect(result.status == 3)
    }

    @Test func splitsAndCleansLines() async throws {
        let lines = LineCollector()
        let script = #"printf 'a\n\n\033[31mrouge\033[0m\navancement 1\ravancement 2\nfin'"#
        _ = try await ProcessRunner().run(shell(script)) { await lines.append($0) }
        #expect(await lines.values == ["a", "", "rouge", "avancement 2", "fin"])
    }

    @Test func reportsMissingExecutable() async {
        await #expect(throws: (any Error).self) {
            try await ProcessRunner().run(Command(executable: URL(filePath: "/absent"), arguments: []))
        }
    }

    @Test func cancellationStopsTheProcess() async throws {
        let command = Command(executable: URL(filePath: "/bin/sleep"), arguments: ["30"])
        let start = ContinuousClock.now
        let task = Task { try await ProcessRunner().run(command) }
        try await Task.sleep(for: .milliseconds(200))
        task.cancel()
        _ = await task.result
        #expect(ContinuousClock.now - start < .seconds(5))
    }
}

private actor LineCollector {
    private(set) var values: [String] = []
    func append(_ line: String) { values.append(line) }
}
