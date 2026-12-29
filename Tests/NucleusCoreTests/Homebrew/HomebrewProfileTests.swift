import Foundation
@testable import NucleusCore
import Testing
import TestSupport

@Suite struct HomebrewProfileTests {
    @Test func acceptsExportedBrewfile() throws {
        let content = """
        # Dépôt
        tap "acme/tools", "https://github.com/acme/homebrew-tools"
        brew "git"
        brew "stripe/stripe-cli/stripe", trusted: true
        brew "redis", restart_service: :changed, link: false
        brew "neovim", args: ["HEAD"]
        cask 'visual-studio-code'
        mas "Final Cut Pro", id: 424389933
        vscode "swift.swift-vscode"
        """
        let brewfile = try Brewfile(Data(content.utf8))
        #expect(brewfile.entries.count == 8)
        #expect(brewfile.entries.last == Brewfile.Entry(kind: .vscode, name: "swift.swift-vscode", source: #"vscode "swift.swift-vscode""#))
        #expect(try Brewfile(Data(brewfile.contents.utf8)) == brewfile)
    }

    @Test(arguments: [
        #"system "rm -rf ~""#, #"brew "git"; system "id""#, ##"brew "#{`id`}""##, #"brew "git" if `id`"#,
        #"brew "git", postinstall: "id""#, #"brew "--force""#, #"brew "a\x41""#, "eval 'x'", #"brew "git", args: ["--x"]"#,
        #"tap "a/b", "file:///etc""#, #"tap "a/b", "https://x#{1}""#, "brew 'git' do", "`id`", #"cask "x", args: { appdir: "/" }"#,
        #"brew "git", link: system("id")"#, "brew \"git\"\u{2028}system 'id'",
    ])
    func refusesExecutableRuby(line: String) {
        #expect(throws: BrewfileError.self) { try Brewfile(Data(line.utf8)) }
    }

    @Test func refusesEmptyAndOversizedFiles() {
        #expect(throws: BrewfileError.empty) { try Brewfile(Data("# rien\n".utf8)) }
        #expect(throws: BrewfileError.tooLarge) { try Brewfile(Data(count: 1_000_001)) }
    }

    @Test func buildsDependencyTree() throws {
        let graph = DependencyGraph(parsing: "a: b c\nb: d\nc: d\nd: \ne: a\n")
        #expect(graph.names == ["a", "b", "c", "d", "e"])
        #expect(graph.related(to: "d", .dependents) == ["b", "c"])
        let tree = graph.tree(from: "a", .dependencies)
        #expect(tree.map(\.name) == ["b", "c"])
        #expect(tree[0].children?.map(\.name) == ["d"])
        #expect(graph.tree(from: "d", .dependents).map(\.name) == ["b", "c"])
        #expect(graph.tree(from: "absent", .dependencies).isEmpty)
    }

    @Test func survivesDependencyCycles() {
        let tree = DependencyGraph(["a": ["b"], "b": ["a"]]).tree(from: "a", .dependencies)
        #expect(tree.first?.children?.first?.isRepeated == true)
        #expect(tree.first?.children?.first?.children == nil)
    }

    @Test func validatesTaps() throws {
        #expect(try BrewAction.tap("acme/tools").arguments(dryRun: false) == ["tap", "acme/tools"])
        for name in ["acme", "a/b/c", "--force", "a/--x", "https://x/y", "a/b c", ""] {
            #expect(throws: HomebrewError.invalidToken) { try BrewAction.tap(name).arguments(dryRun: false) }
        }
        #expect(!BrewAction.untap("a/b").supportsDryRun)
        #expect(!BrewAction.installBundle(URL(filePath: "/x")).supportsDryRun)
    }

    @Test func installsOnlyVerifiedContents() async throws {
        let contents = LockedText()
        let runner = RecordingRunner { command in
            let file = command.arguments.last?.replacing("--file=", with: "") ?? ""
            contents.set((try? String(contentsOfFile: file, encoding: .utf8)) ?? "")
            return CommandResult()
        }
        let service = HomebrewService(executable: URL(filePath: "/opt/homebrew/bin/brew"), runner: runner)
        let brewfile = try Brewfile(Data("# note\nbrew \"git\"\n".utf8))
        try await service.install(brewfile, dryRun: true) { _ in }
        #expect(runner.commands.isEmpty)
        try await service.install(brewfile, dryRun: false) { _ in }
        #expect(contents.value == "brew \"git\"\n")
        let file = try #require(runner.commands.first?.arguments.last).replacing("--file=", with: "")
        #expect(!FileInspector.exists(file))
    }

    @Test func readsTapsAndReportsFailures() async throws {
        let json = #"[{"name":"acme/tools","remote":"https://x","official":false,"formula_names":["acme/tools/a"],"cask_tokens":[]}]"#
        let brew = URL(filePath: "/opt/homebrew/bin/brew")
        let service = HomebrewService(executable: brew, runner: RecordingRunner { _ in CommandResult(output: Data(json.utf8)) })
        #expect(try await service.taps().first?.formulae == ["acme/tools/a"])
        let failing = HomebrewService(executable: brew, runner: RecordingRunner { _ in CommandResult(error: Data("panne".utf8), status: 1) })
        await #expect(throws: HomebrewError.commandFailed(command: "tap-info", status: 1, message: "panne")) { try await failing.taps() }
    }
}

private final class LockedText: @unchecked Sendable {
    private let lock = NSLock()
    private var text = ""

    var value: String { lock.withLock { text } }
    func set(_ newValue: String) { lock.withLock { text = newValue } }
}
