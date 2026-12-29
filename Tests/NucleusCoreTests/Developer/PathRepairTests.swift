import Foundation
@testable import NucleusCore
import Testing
import TestSupport

@Suite struct PathRepairTests {
    private let sandbox: Sandbox
    private let inspector: EnvironmentInspector
    private let configuration: ConfigurationService
    private var home: URL { sandbox.layout.home }

    init() throws {
        sandbox = try Sandbox()
        inspector = EnvironmentInspector(layout: sandbox.layout, shell: URL(filePath: "/bin/zsh"))
        configuration = ConfigurationService(layout: sandbox.layout, runner: RecordingRunner())
        try sandbox.makeFile(sandbox.layout.home.appending(path: "bin/tool"))
    }

    @Test func removesTheLineThatAddsTheDuplicate() async throws {
        let profile = "export PATH=\"$PATH:$HOME/bin\"\n"
        let original = "alias a=b\n# note\nexport PATH=\"$PATH:\(home.path)/bin\"\nalias c=d\n"
        try write(profile, ".zprofile")
        let file = try write(original, ".zshrc")
        try FileManager.default.setAttributes([.posixPermissions: 0o640], ofItemAtPath: file.path)

        let entries = try await entries(home.appending(path: "bin").path)
        #expect(entries.map(\.originLabel) == ["~/.zprofile:1", "~/.zshrc:3"])
        #expect(entries.map { $0.removal != nil } == [false, true])
        let duplicate = try #require(entries.last)

        try await service.remove(duplicate, dryRun: true)
        #expect(try read(".zshrc") == original)
        try await service.remove(duplicate, dryRun: false)
        #expect(try read(".zshrc") == "alias a=b\n# note\nalias c=d\n")
        #expect(try read(".zprofile") == profile)
        #expect(try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int == 0o640)
        #expect(try await self.entries(home.appending(path: "bin").path).map(\.status) == [.valid])

        try await configuration.undo(try #require(await configuration.changes().first), dryRun: false)
        #expect(try read(".zshrc") == original)
    }

    @Test func removesPrependedDuplicate() async throws {
        try write("export PATH=\"$HOME/bin:$PATH\"\n", ".zprofile")
        try write("PATH=$HOME/bin:$PATH\n", ".zshrc")
        let entries = try await entries(home.appending(path: "bin").path)
        #expect(entries.map(\.originLabel) == ["~/.zshrc:1", "~/.zprofile:1"])
        try await service.remove(try #require(entries.last), dryRun: false)
        #expect(try read(".zprofile") == "")
    }

    @Test func removesMissingFolderWithSpaces() async throws {
        try write("export PATH=\"$PATH:/absent folder/bin\"\n", ".zprofile")
        let entry = try #require(try await entries("/absent folder/bin").first)
        #expect(entry.status == .missing)
        try await service.remove(entry, dryRun: false)
        #expect(try await entries("/absent folder/bin").isEmpty)
    }

    @Test func putsTheFileBackWhenThePathChangesOtherwise() async throws {
        let original = "export PATH=\"$PATH:/absent\"\n[[ ${path[-1]} == *sent ]] && export PATH=\"$HOME/bin:$PATH\"\n"
        try write(original, ".zshrc")
        let entry = try #require(try await entries("/absent").first)
        await #expect(throws: PathRepairError.restored) { try await service.remove(entry, dryRun: false) }
        #expect(try read(".zshrc") == original)
        #expect(await configuration.changes().map(\.isUndone) == [true])
    }

    @Test func refusesFileChangedMeanwhile() async throws {
        try write("export PATH=\"$PATH:/absent\"\n", ".zshrc")
        let entry = try #require(try await entries("/absent").first)
        let updated = "alias a=b\nexport PATH=\"$PATH:/absent\"\n"
        try write(updated, ".zshrc")
        await #expect(throws: PathRepairError.changed) { try await service.remove(entry, dryRun: false) }
        #expect(try read(".zshrc") == updated)
    }

    @Test(arguments: [
        "if true; then\nexport PATH=\"$PATH:/absent\"\nfi\n",
        "add() {\nexport PATH=\"$PATH:/absent\"\n}\nadd\n",
        "true && \\\nexport PATH=\"$PATH:/absent\"\n",
        "export PATH=\"$PATH:/absent:/usr/bin\"\n",
        "export PATH=\"$PATH:/absent\"; alias a=b\n",
        "path+=(/absent)\n",
        "for i in 1 2; do export PATH=\"$PATH:/absent\"; done\n",
        "cat <<END >/dev/null\nEND\nexport PATH=\"$PATH:/absent\"\n",
    ])
    func leavesOtherLinesAlone(_ text: String) async throws {
        try write(text, ".zshrc")
        let entries = try await entries("/absent")
        #expect(!entries.isEmpty)
        #expect(entries.allSatisfy { $0.removal == nil })
    }

    @Test func leavesLinkedFilesAlone() async throws {
        let target = try sandbox.makeFile(home.appending(path: "dotfiles/zshrc"), contents: Data("export PATH=\"$PATH:/absent\"\n".utf8))
        try FileManager.default.createSymbolicLink(at: home.appending(path: ".zshrc"), withDestinationURL: target)
        #expect(try await entries("/absent").map { $0.removal == nil } == [true])
        let removal = PathRemoval(file: home.appending(path: ".zshrc"), line: 1, text: "export PATH=\"$PATH:/absent\"")
        await #expect(throws: ConfigurationError.notAllowed) { try await configuration.remove(removal, dryRun: false) }
    }

    @Test func recognizesFoldersOfMacOS() async throws {
        let runner = RecordingRunner { _ in CommandResult(output: Data("nucleus-environment\nPATH=/pkg/env/nucleus-test/bin:/absent\0".utf8)) }
        let report = try await EnvironmentInspector(layout: sandbox.layout, runner: runner, shell: URL(filePath: "/bin/zsh")).report()
        #expect(report.path.map(\.status) == [.optional, .missing])
    }

    private var service: PathRepairService { PathRepairService(inspector: inspector, configuration: configuration) }

    private func entries(_ path: String) async throws -> [PathEntry] { try await inspector.report().path.filter { $0.path == path } }

    @discardableResult
    private func write(_ text: String, _ name: String) throws -> URL {
        let file = home.appending(path: name)
        try Data(text.utf8).write(to: file)
        return file
    }

    private func read(_ name: String) throws -> String { try String(contentsOf: home.appending(path: name), encoding: .utf8) }
}
