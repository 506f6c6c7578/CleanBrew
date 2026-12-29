import Foundation
@testable import NucleusCore
import Testing
import TestSupport

@Suite struct CleaningTests {
    private let sandbox: Sandbox
    private let safety: SafetyGuard
    private let journal: OperationJournal

    init() throws {
        sandbox = try Sandbox()
        safety = SafetyGuard(layout: sandbox.layout)
        journal = OperationJournal(fileURL: OperationJournal.defaultURL(layout: sandbox.layout))
    }

    private func cleaner(_ trash: (any Trashing)? = nil) -> SafeCleanerService {
        SafeCleanerService(trash: trash ?? FolderTrash(directory: sandbox.trashDirectory), journal: journal)
    }

    private func cache(_ name: String = "com.editeur.app") throws -> CleanableFile {
        try safety.cleanableFile(at: sandbox.makeDirectory(sandbox.library("Caches/\(name)")), scope: .libraryEntry)
    }

    private func uninstaller(
        runner: RecordingRunner = RecordingRunner(),
        runtime: StubRuntime = StubRuntime(),
        trash: (any Trashing)? = nil
    ) -> UninstallService {
        UninstallService(
            brew: HomebrewService(executable: URL(filePath: "/opt/homebrew/bin/brew"), runner: runner),
            cleaner: cleaner(trash),
            journal: journal,
            launchItems: LaunchItemService(runner: runner),
            runtime: runtime
        )
    }

    @Test func dryRunChangesNothing() async throws {
        let file = try cache()
        let outcomes = try await cleaner().clean([file], origin: "Test", safety: safety, dryRun: true)
        #expect(outcomes.map(\.result) == [.simulated])
        #expect(FileInspector.exists(file.url.path))
        #expect(await journal.entries().isEmpty)
    }

    @Test func trashesLogsAndRestores() async throws {
        let file = try cache()
        let service = cleaner()
        _ = try await service.clean([file], origin: "Test", safety: safety, dryRun: false)
        #expect(!FileInspector.exists(file.url.path))

        let reloaded = OperationJournal(fileURL: OperationJournal.defaultURL(layout: sandbox.layout))
        let entry = try #require(await reloaded.entries().first)
        #expect(entry.sourcePath == file.url.path)
        #expect(entry.isRestorable)

        try await service.restore(entry, safety: safety)
        #expect(FileInspector.exists(file.url.appending(path: "donnees").path))
        #expect(await journal.entries().first?.status == .restored)
    }

    @Test func forgetsItemsRemovedFromTrash() async throws {
        let service = cleaner()
        let names = ["com.editeur.vide", "com.editeur.remplace", "com.editeur.garde"]
        let files = try names.map { try cache($0) }
        _ = try await service.clean(files, origin: "Test", safety: safety, dryRun: false)
        let entries = await journal.entries()
        func entry(_ file: CleanableFile) throws -> JournalEntry { try #require(entries.first { $0.sourcePath == file.url.path }) }
        func trashed(_ file: CleanableFile) throws -> URL { URL(filePath: try #require(try entry(file).trashPath)) }

        try FileManager.default.removeItem(at: trashed(files[0]))
        let occupied = try trashed(files[1])
        try FileManager.default.moveItem(at: occupied, to: occupied.appendingPathExtension("ancien"))
        try sandbox.makeDirectory(occupied)

        let current = await journal.currentEntries()
        #expect(current.filter(\.isRestorable).map(\.sourcePath) == [files[2].url.path])
        #expect(current.count { $0.status == .removedFromTrash } == 2)
        await #expect(throws: RestoreError.missingFromTrash) { try await service.restore(try entry(files[1]), safety: safety) }
        #expect(!FileInspector.exists(files[1].url.path))

        try await journal.removeFinishedEntries()
        #expect(await journal.entries().map(\.sourcePath) == [files[2].url.path])
    }

    @Test func keepsItemsOfUnavailableTrash() {
        let entry = JournalEntry(
            origin: "x", sourcePath: "/Applications/A.app", trashPath: "/Volumes/Absent-\(UUID().uuidString)/.Trashes/501/A.app",
            scope: .application, status: .trashed
        )
        #expect(entry.current.isRestorable)
    }

    @Test func readsJournalWrittenBeforeInodes() async throws {
        let old = """
        [{"date":"2026-12-25T19:47:00Z","id":"\(UUID().uuidString)","origin":"A","scope":"libraryEntry",
        "sourcePath":"/x/com.a.b","status":"trashed","trashPath":"/x/.Trash/com.a.b"}]
        """
        try sandbox.makeFile(OperationJournal.defaultURL(layout: sandbox.layout), contents: Data(old.utf8))
        #expect(await journal.entries().map(\.trashInode) == [nil])
    }

    @Test func movesProtectedItemsWithOneAuthorization() async throws {
        try FileManager.default.createDirectory(at: sandbox.trashDirectory, withIntermediateDirectories: true)
        try sandbox.makeFile(sandbox.trashDirectory.appending(path: "com.editeur.app"), contents: Data("ancien".utf8))
        let files = [try cache("com.editeur.app"), try cache("com.editeur.l'app $(touch x) \"y\"")]
        let service = cleaner(ProtectedTrash(system: SystemTrash(layout: sandbox.layout, runner: UnprivilegedAdministrator())))

        let outcomes = try await service.clean(files, origin: "Test", safety: safety, dryRun: false)
        #expect(outcomes.map(\.result) == [.trashed, .trashed])
        #expect(files.allSatisfy { !FileInspector.exists($0.url.path) })
        #expect(try String(contentsOf: sandbox.trashDirectory.appending(path: "com.editeur.app"), encoding: .utf8) == "ancien")

        for entry in await journal.entries() { try await service.restore(entry, safety: safety) }
        #expect(files.allSatisfy { FileInspector.fingerprint(of: $0.url.path) == $0.fingerprint })
    }

    @Test func reportsRefusedAuthorization() async throws {
        try FileManager.default.createDirectory(at: sandbox.trashDirectory, withIntermediateDirectories: true)
        let runner = RecordingRunner { _ in CommandResult(error: Data("execution error: annulé (-128)".utf8), status: 1) }
        let files = [try cache("com.editeur.un"), try cache("com.editeur.deux")]
        let trash = ProtectedTrash(system: SystemTrash(layout: sandbox.layout, runner: runner))
        let outcomes = try await cleaner(trash).clean(files, origin: "Test", safety: safety, dryRun: false)
        #expect(outcomes.allSatisfy { $0.problem == AdministratorError.cancelled.localizedDescription })
        #expect(runner.commands.count == 1)
        #expect(files.allSatisfy { FileInspector.exists($0.url.path) })
    }

    @Test func restoreNeverOverwrites() async throws {
        let file = try cache()
        let service = cleaner()
        _ = try await service.clean([file], origin: "Test", safety: safety, dryRun: false)
        try sandbox.makeDirectory(file.url)
        let entry = try #require(await journal.entries().first)
        await #expect(throws: RestoreError.destinationOccupied) { try await service.restore(entry, safety: safety) }
    }

    @Test func restoreRejectsForgedJournal() async throws {
        let outside = try sandbox.makeFile(sandbox.layout.home.appending(path: "Documents/secret"))
        let destination = sandbox.library("LaunchAgents/com.pirate.agent.plist").path
        let forgedSource = JournalEntry(origin: "x", sourcePath: destination, trashPath: outside.path, scope: .libraryEntry, status: .trashed)
        await #expect(throws: RestoreError.notRestorable) { try await cleaner().restore(forgedSource, safety: safety) }

        let trashed = try sandbox.makeFile(sandbox.trashDirectory.appending(path: "fichier"))
        let forgedDestination = JournalEntry(
            origin: "x", sourcePath: sandbox.layout.home.appending(path: ".zshrc/x").path + "/../../.ssh/authorized_keys",
            trashPath: trashed.path, scope: .declaredPath, status: .trashed
        )
        await #expect(throws: SafetyViolation.malformedPath) { try await cleaner().restore(forgedDestination, safety: safety) }
    }

    @Test func revalidatesBeforeDeleting() async throws {
        let forged = CleanableFile(
            url: try sandbox.makeDirectory(sandbox.layout.home.appending(path: "Documents/projet")),
            fingerprint: FileFingerprint(device: 0, inode: 0), scope: .libraryEntry
        )
        let outcomes = try await cleaner().clean([forged], origin: "Test", safety: safety, dryRun: false)
        #expect(outcomes.first?.problem != nil)
        #expect(FileInspector.exists(forged.url.path))
    }

    @Test func removesNestedSelections() throws {
        let parent = try cache("com.editeur.app")
        let child = CleanableFile(url: parent.url.appending(path: "donnees"), fingerprint: parent.fingerprint, scope: .declaredPath)
        let sibling = try cache("com.editeur.app2")
        #expect(Set(SafeCleanerService.removingNested([child, sibling, parent])) == [parent, sibling])
    }

    @Test func preservesCorruptedJournal() async throws {
        let url = OperationJournal.defaultURL(layout: sandbox.layout)
        try sandbox.makeFile(url, contents: Data("{corrompu".utf8))
        #expect(await journal.entries().isEmpty)
        let siblings = FileInspector.children(of: url.deletingLastPathComponent()).map(\.lastPathComponent)
        #expect(siblings.contains { $0.contains("corrupted") })
    }

    @Test func keepsResidualsWhenApplicationRemovalFails() async throws {
        let app = try sandbox.makeApp("Atelier", identifier: "com.studiox.atelier")
        let file = try cache("com.studiox.atelier")
        await #expect(throws: UninstallError.self) {
            try await uninstaller(trash: FailingTrash()).uninstall(
                UninstallRequest(app: app, cask: nil, files: [file]),
                safety: safety, options: CleaningOptions(dryRun: false)
            ) { _ in }
        }
        #expect(FileInspector.exists(file.url.path))
        #expect(FileInspector.exists(app.bundleURL.path))
    }

    @Test func keepsEverythingWhenHomebrewFails() async throws {
        let app = try sandbox.makeApp("Atelier", identifier: "com.studiox.atelier")
        let file = try cache("com.studiox.atelier")
        let cask = BrewPackage(kind: .cask, token: "atelier", name: "Atelier", installedVersion: "1", latestVersion: "1")
        await #expect(throws: HomebrewError.self) {
            try await uninstaller(runner: RecordingRunner { _ in CommandResult(status: 1) }).uninstall(
                UninstallRequest(app: app, cask: cask, files: [file]),
                safety: safety, options: CleaningOptions(dryRun: false)
            ) { _ in }
        }
        #expect(FileInspector.exists(file.url.path))
    }

    private func agent(for app: AppIdentity) throws -> CleanableFile {
        let url = try sandbox.makePropertyList(sandbox.library("LaunchAgents/\(app.bundleIdentifier).plist"), [
            "Label": app.bundleIdentifier, "Program": app.bundleURL.path + "/Contents/MacOS/agent",
        ])
        return try safety.cleanableFile(at: url, scope: .libraryEntry)
    }

    @Test func keepsAgentLoadedWhenHomebrewFails() async throws {
        let app = try sandbox.makeApp("Atelier", identifier: "com.studiox.atelier")
        let cask = BrewPackage(kind: .cask, token: "atelier", name: "Atelier", installedVersion: "1", latestVersion: "1")
        let runner = RecordingRunner { _ in CommandResult(status: 1) }
        let request = UninstallRequest(app: app, cask: cask, files: [try agent(for: app)])
        await #expect(throws: HomebrewError.self) {
            try await uninstaller(runner: runner).uninstall(
                request, safety: safety, options: CleaningOptions(dryRun: false)
            ) { _ in }
        }
        #expect(!runner.commands.contains { $0.arguments.contains("bootout") })
    }

    @Test func keepsAgentFileWhenUnloadingFails() async throws {
        let app = try sandbox.makeApp("Atelier", identifier: "com.studiox.atelier")
        let agent = try agent(for: app)
        let file = try cache("com.studiox.atelier")
        let runner = RecordingRunner { command in
            command.arguments.first == "list"
                ? CommandResult(output: Data("PID\tStatus\tLabel\n1\t0\tcom.studiox.atelier".utf8))
                : CommandResult(status: 5)
        }
        let outcomes = try await uninstaller(runner: runner).uninstall(
            UninstallRequest(app: app, cask: nil, files: [agent, file]),
            safety: safety, options: CleaningOptions(dryRun: false)
        ) { _ in }
        #expect(outcomes.filter { $0.problem != nil }.map(\.url) == [agent.url])
        #expect(FileInspector.exists(agent.url.path))
        #expect(!FileInspector.exists(file.url.path))
    }

    @Test func preservesUnreadableJournal() async throws {
        let url = OperationJournal.defaultURL(layout: sandbox.layout)
        try sandbox.makeFile(url, contents: Data("[]".utf8))
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: url.path)
        try await journal.ensureWritable()
        #expect(FileInspector.children(of: url.deletingLastPathComponent()).count == 2)
    }

    @Test func uninstallsCaskThenResiduals() async throws {
        let app = try sandbox.makeApp("Atelier", identifier: "com.studiox.atelier")
        let file = try cache("com.studiox.atelier")
        let cask = BrewPackage(kind: .cask, token: "atelier", name: "Atelier", installedVersion: "1", latestVersion: "1")
        let path = app.bundleURL.path
        let runner = RecordingRunner { command in
            if command.arguments.first == "uninstall" { try? FileManager.default.removeItem(atPath: path) }
            return CommandResult()
        }
        let outcomes = try await uninstaller(runner: runner).uninstall(
            UninstallRequest(app: app, cask: cask, files: [file]),
            safety: safety, options: CleaningOptions(dryRun: false)
        ) { _ in }
        #expect(outcomes.map(\.result) == [.trashed, .trashed])
        #expect(runner.commands.map(\.arguments) == [["uninstall", "--cask", "atelier"]])
        #expect(!FileInspector.exists(file.url.path))
    }

    @Test func refusesRunningApplication() async throws {
        let app = try sandbox.makeApp("Atelier", identifier: "com.studiox.atelier")
        let runtime = StubRuntime(running: [app.bundleIdentifier], refusesToQuit: true)
        await #expect(throws: UninstallError.stillRunning("Atelier")) {
            try await uninstaller(runtime: runtime).uninstall(
                UninstallRequest(app: app, cask: nil, files: []),
                safety: safety, options: CleaningOptions(dryRun: false)
            ) { _ in }
        }
        #expect(FileInspector.exists(app.bundleURL.path))
    }

    @Test func keepsResidualsOfReinstalledApplication() async throws {
        let app = try sandbox.makeApp("Atelier", identifier: "com.studiox.atelier")
        let file = try cache("com.studiox.atelier")
        await #expect(throws: UninstallError.stillInstalled("Atelier")) {
            try await uninstaller().uninstall(
                UninstallRequest(app: app, cask: nil, files: [file], isApplicationRemoved: true),
                safety: safety, options: CleaningOptions(dryRun: false)
            ) { _ in }
        }
        #expect(FileInspector.exists(file.url.path))
    }

    @Test func detectsOnlyGenuineRemovals() throws {
        let kept = try sandbox.makeApp("Present", identifier: "com.studiox.present")
        let moved = AppIdentity(bundleIdentifier: "com.studiox.deplacee", displayName: "Deplacee", names: [], bundleURL: URL(filePath: "/absent/A.app"))
        let removed = AppIdentity(bundleIdentifier: "com.studiox.supprimee", displayName: "Supprimee", names: [], bundleURL: URL(filePath: "/absent/B.app"))
        let apps = [kept, moved, removed].map { InstalledApp(identity: $0, version: nil, isFromAppStore: false, lastUsed: nil) }
        let runtime = StubRuntime(installed: ["com.studiox.deplacee": [URL(filePath: "/Volumes/USB/A.app")]])
        #expect(ApplicationWatcher.removedApplications(among: apps, runtime: runtime).map(\.identity) == [removed])
    }
}

@Suite struct LaunchItemServiceTests {
    @Test func parsesLaunchctlOutput() {
        let disabled = """
        \tdisabled services = {
        \t\t"com.a.agent" => disabled
        \t\t"com.b.agent" => enabled
        \t\t"com.c.agent" => true
        \t}
        """
        #expect(LaunchItemService.parseDisabledLabels(disabled) == ["com.a.agent", "com.c.agent"])
        #expect(LaunchItemService.parseLoadedLabels("PID\tStatus\tLabel\n12\t0\tcom.a.agent\n-\t0\tcom.b.agent") == ["com.a.agent", "com.b.agent"])
    }

    @Test(arguments: ["com.a.agent; rm -rf /", "com.apple.Finder", "-w", "a b"])
    func refusesUnsafeLabels(label: String) async {
        let runner = RecordingRunner()
        let file = CleanableFile(url: URL(filePath: "/x"), fingerprint: FileFingerprint(device: 0, inode: 0), scope: .libraryEntry)
        let item = LaunchItem(file: file, label: label, domain: .daemon, program: nil, isProgramMissing: false, ownerName: nil, isEnabled: true, isLoaded: true)
        await #expect(throws: LaunchItemError.self) { try await LaunchItemService(runner: runner).setEnabled(false, for: item) }
        #expect(runner.commands.isEmpty)
    }

    @Test func reportsRecreatedAndCompletedLaunchItems() throws {
        let sandbox = try Sandbox()
        let agent = sandbox.library("LaunchAgents/com.acme.agent.plist")
        var tracker = LaunchItemTracker(layout: sandbox.layout)
        try sandbox.makePropertyList(agent, ["Label": "com.acme.agent"])
        #expect(tracker.takeAdded() == [agent.path])
        #expect(tracker.takeAdded().isEmpty)

        try FileManager.default.removeItem(at: agent)
        tracker.forgetRemoved()
        try sandbox.makePropertyList(agent, [:])
        #expect(tracker.takeAdded().isEmpty)
        try sandbox.makePropertyList(agent, ["Label": "com.acme.agent"])
        tracker.forgetRemoved()
        #expect(tracker.takeAdded() == [agent.path])

        try sandbox.makePropertyList(sandbox.library("LaunchAgents/com.acme.other.plist"), ["Label": "com.acme.other"])
        tracker.acknowledgeAll()
        #expect(tracker.takeAdded().isEmpty)
    }

    @Test func inspectsLaunchedPrograms() async throws {
        let sandbox = try Sandbox()
        let script = try sandbox.makeFile(sandbox.layout.home.appending(path: "Mes outils/agent.sh"))
        func makeAgent(_ label: String, _ values: [String: Any]) throws -> String {
            let url = sandbox.library("LaunchAgents/\(label).plist")
            return try sandbox.makePropertyList(url, values.merging(["Label": label]) { $1 }).path
        }
        let paths = [
            try makeAgent("com.acme.script", ["ProgramArguments": [script.path]]),
            try makeAgent("com.acme.shell", ["ProgramArguments": ["/bin/sh", "-c", "exit"]]),
            try makeAgent("com.acme.gone", ["Program": "/introuvable"]),
        ]
        var tracker = LaunchItemTracker(layout: sandbox.layout)
        #expect(tracker.takeAdded() == Set(paths))
        let items = await LaunchItemService(runner: RecordingRunner())
            .items(safety: SafetyGuard(layout: sandbox.layout), index: OwnershipIndex(applications: []))
        let byLabel = Dictionary(uniqueKeysWithValues: items.map { ($0.label, $0) })
        #expect(byLabel["com.acme.script"]?.hasUntrustedProgram == true)
        #expect(byLabel["com.acme.script"]?.delegatesToAppleTool == false)
        #expect(byLabel["com.acme.shell"]?.delegatesToAppleTool == true)
        #expect(byLabel["com.acme.shell"]?.arguments == ["-c", "exit"])
        #expect(byLabel["com.acme.gone"]?.signature == nil)
        #expect(byLabel["com.acme.gone"]?.isProgramMissing == true)
    }

    @Test func passesArgumentsSeparatelyToAdministratorScript() async throws {
        let runner = RecordingRunner()
        let file = CleanableFile(url: URL(filePath: "/x"), fingerprint: FileFingerprint(device: 0, inode: 0), scope: .libraryEntry)
        let item = LaunchItem(file: file, label: "com.a.agent", domain: .daemon, program: nil, isProgramMissing: false, ownerName: nil, isEnabled: true, isLoaded: false)
        try await LaunchItemService(runner: runner).setEnabled(false, for: item)
        #expect(runner.commands.count == 1)
        #expect(runner.commands.first?.executable.path == "/usr/bin/osascript")
        #expect(runner.commands.first?.arguments[2...3] == ["--", "'/bin/launchctl' 'disable' 'system/com.a.agent'"])
    }
}
