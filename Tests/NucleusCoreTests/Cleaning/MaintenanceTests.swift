import Foundation
@testable import NucleusCore
import Testing
import TestSupport

@Suite struct MaintenanceTests {
    private static let runtimeID = "1B8B2D2C-6A0B-4C5E-9F61-0C2B7D3E4F50"
    private static let oldDevice = "2B8B2D2C-6A0B-4C5E-9F61-0C2B7D3E4F50"
    private static let openDevice = "3B8B2D2C-6A0B-4C5E-9F61-0C2B7D3E4F50"

    @Test func parsesOnlySnapshotDates() {
        let snapshots = TimeMachineSnapshotService.parse("""
        Snapshot dates for volume group containing disk /:
        2026-12-24-101500
        2026-12-26-093012
        com.apple.os.update-MSUPrepareUpdate
        2026-99-99-999999
        """)
        #expect(snapshots.map(\.id) == ["2026-12-26-093012", "2026-12-24-101500"])
    }

    @Test func deletesSnapshotsAsAdministratorOnlyWhenRefused() async throws {
        for requiresAdministrator in [false, true] {
            let system = FakeSnapshots(["2026-12-24-101500", "2026-12-26-093012"], requiresAdministrator: requiresAdministrator)
            let service = TimeMachineSnapshotService(runner: system)
            let target = try #require(try await service.snapshots().last)
            try await service.delete([target])
            #expect(try await service.snapshots().map(\.id) == ["2026-12-26-093012"])
            #expect(system.administratorCalls == (requiresAdministrator ? 1 : 0))
        }
    }

    @Test func reportsKeptSnapshots() async throws {
        let service = TimeMachineSnapshotService(runner: FakeSnapshots(["2026-12-24-101500"], isLocked: true))
        let snapshots = try await service.snapshots()
        await #expect(throws: TimeMachineSnapshotError.self) { try await service.delete(snapshots) }
    }

    @Test func parsesSimulators() throws {
        let inventory = try SimulatorService.parse(runtimes: Data(Self.runtimes().utf8), devices: Data(Self.devices().utf8))
        let runtime = try #require(inventory.runtimes.first)
        #expect(runtime.name == "iOS 17.0.1")
        #expect(runtime.size == 7_000_000_000)
        #expect(runtime.deviceCount == 1)
        #expect(runtime.isInUse)
        #expect(runtime.lastUsed != nil)
        #expect(inventory.devices.map(\.name) == ["iPhone 15", "iPhone 8"])
        #expect(inventory.devices.map(\.runtimeName) == ["iOS 17.0.1", "iOS 15.2"])
        #expect(inventory.unavailableDevices.map(\.id) == [Self.oldDevice])
        #expect(throws: SimulatorError.self) { try SimulatorService.parse(runtimes: Data("[]".utf8), devices: Data()) }
    }

    @Test func deletesOnlyClosedSimulators() async throws {
        let runner = Self.simulatorRunner()
        let service = SimulatorService(developerDirectory: URL(filePath: "/Xcode"), runner: runner)
        let inventory = try await service.inventory()
        let runtime = try #require(inventory.runtimes.first)
        await #expect(throws: SimulatorError.self) { try await service.delete(runtime) }
        await #expect(throws: SimulatorError.self) { try await service.delete(inventory.devices) }
        await #expect(throws: SimulatorError.self) { try await service.delete([]) }
        #expect(!runner.commands.contains { $0.arguments.contains("delete") })
        try await service.delete(inventory.unavailableDevices)
        #expect(runner.commands.last?.arguments == ["delete", Self.oldDevice])
        #expect(runner.commands.last?.executable.path == "/Xcode/usr/bin/simctl")
    }

    @Test func deletesClosedRuntime() async throws {
        let runner = Self.simulatorRunner(state: "Shutdown")
        let service = SimulatorService(developerDirectory: URL(filePath: "/Xcode"), runner: runner)
        try await service.delete(try #require(try await service.inventory().runtimes.first))
        #expect(runner.commands.last?.arguments == ["runtime", "delete", Self.runtimeID])
    }

    @Test func parsesSpotlightVolumes() {
        let volumes = SpotlightService.parse("""
        /:
        \tIndexing enabled.\u{20}
        /System/Volumes/Data:
        \tIndexing enabled.\u{20}
        /Volumes/Disque externe:
        \tIndexing disabled.
        /Volumes/Cle:
        \tError: unknown indexing state.
        """)
        #expect(volumes.map(\.path) == ["/", "/Volumes/Disque externe", "/Volumes/Cle"])
        #expect(volumes.map(\.indexing) == [.enabled, .disabled, .unknown])
    }

    @Test func rebuildsOnlyIndexedVolumes() async throws {
        let status = "/:\n\tIndexing enabled.\n/Volumes/L'ete:\n\tIndexing enabled.\n/Volumes/Archives:\n\tIndexing disabled.\n"
        let runner = RecordingRunner { _ in CommandResult(output: Data(status.utf8)) }
        let service = SpotlightService(runner: runner)
        let volumes = try await service.volumes()
        try await service.rebuildIndex(of: volumes[0])
        #expect(runner.commands.last?.arguments[3] == "'/usr/bin/mdutil' '-E' '/' '/System/Volumes/Data'")
        try await service.rebuildIndex(of: volumes[1])
        #expect(runner.commands.last?.arguments[3] == #"'/usr/bin/mdutil' '-E' '/Volumes/L'\''ete'"#)
        let count = runner.commands.count
        await #expect(throws: SpotlightError.self) { try await service.rebuildIndex(of: volumes[2]) }
        #expect(runner.commands.count == count + 1)
    }

    @Test func detectsSilentSpotlightFailure() async throws {
        let runner = RecordingRunner { command in
            let isStatus = command.arguments.contains("-s")
            return CommandResult(output: Data((isStatus ? "/:\n\tIndexing enabled.\n" : "Error: invalid path").utf8))
        }
        let service = SpotlightService(runner: runner)
        let volume = try #require(try await service.volumes().first)
        await #expect(throws: SpotlightError.self) { try await service.rebuildIndex(of: volume) }
    }

    @Test func linksCommandWithoutReplacingOthers() async throws {
        let sandbox = try Sandbox()
        let application = sandbox.layout.root.appending(path: "Applications/Nucleus.app")
        let directory = sandbox.layout.root.appending(path: "bin")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let installer = CommandLineToolInstaller(application: application, directories: [directory])
        await #expect(throws: CommandLineToolError.self) { try await installer.install() }
        try sandbox.makeFile(application.appending(path: "Contents/MacOS/nucleus-cli"))

        let link = directory.appending(path: "nucleus")
        try sandbox.makeFile(link)
        await #expect(throws: CommandLineToolError.self) { try await installer.install() }
        try await installer.uninstall()
        #expect(FileInspector.kind(of: link.path) == .regularFile)

        try FileManager.default.removeItem(at: link)
        try FileManager.default.createSymbolicLink(
            atPath: link.path, withDestinationPath: "/Ancien/Nucleus.app/Contents/MacOS/nucleus-cli"
        )
        try await installer.install()
        #expect(installer.installedLink == link)
        try await installer.uninstall()
        #expect(!FileInspector.exists(link.path))
    }

    @Test func sharesJournalBetweenProcesses() async throws {
        let sandbox = try Sandbox()
        let url = sandbox.library("journal.json")
        let (application, terminal) = (OperationJournal(fileURL: url), OperationJournal(fileURL: url))
        #expect(await application.entries().isEmpty)
        try await withThrowingTaskGroup(of: Void.self) { group in
            for journal in [application, terminal] {
                for index in 0 ..< 20 {
                    group.addTask {
                        try await journal.append(JournalEntry(origin: "Test", sourcePath: "/x/\(index)", scope: .libraryEntry, status: .failed))
                    }
                }
            }
            try await group.waitForAll()
        }
        #expect(await application.entries().count == 40)
        #expect(await terminal.entries().map(\.id) == application.entries().map(\.id))
    }

    @Test func readsStoredExclusions() {
        #expect(StoredPreferences.exclusions(from: ["com.acme", "x"]).map(\.value) == ["com.acme"])
        #expect(StoredPreferences.exclusions(from: "com.acme").isEmpty)
        #expect(StoredPreferences.exclusions(from: nil).isEmpty)
    }

    private static func simulatorRunner(state: String = "Booted") -> RecordingRunner {
        RecordingRunner { command in
            guard command.arguments.contains("list") else { return CommandResult() }
            return CommandResult(output: Data((command.arguments[0] == "runtime" ? runtimes() : devices(state: state)).utf8))
        }
    }

    private static func runtimes() -> String {
        """
        {"\(runtimeID)": {"identifier": "\(runtimeID)", "runtimeIdentifier": "com.apple.CoreSimulator.SimRuntime.iOS-17-0",
        "version": "17.0.1", "state": "Ready", "deletable": true, "sizeBytes": 7000000000, "lastUsedAt": "2026-10-05T08:00:00Z"}}
        """
    }

    private static func devices(state: String = "Booted") -> String {
        """
        {"devices": {
        "com.apple.CoreSimulator.SimRuntime.iOS-17-0": [{"udid": "\(openDevice)", "name": "iPhone 15", "state": "\(state)",
        "isAvailable": true, "dataPathSize": 5000, "lastBootedAt": "2026-10-05T08:00:00Z"}],
        "com.apple.CoreSimulator.SimRuntime.iOS-15-2": [{"udid": "\(oldDevice)", "name": "iPhone 8", "state": "Shutdown",
        "isAvailable": false, "availabilityError": "runtime profile not found", "dataPathSize": 10},
        {"udid": "all", "name": "Piege", "state": "Shutdown", "isAvailable": false}]}}
        """
    }
}

private final class FakeSnapshots: CommandRunning, @unchecked Sendable {
    private let lock = NSLock()
    private let requiresAdministrator: Bool
    private let isLocked: Bool
    private var dates: [String]
    private var elevated = 0

    init(_ dates: [String], requiresAdministrator: Bool = false, isLocked: Bool = false) {
        self.dates = dates
        self.requiresAdministrator = requiresAdministrator
        self.isLocked = isLocked
    }

    var administratorCalls: Int { lock.withLock { elevated } }

    func events(for command: Command) -> AsyncThrowingStream<CommandEvent, any Error> {
        let output = lock.withLock { () -> String in
            let isElevated = command.executable.lastPathComponent == "osascript"
            if isElevated { elevated += 1 }
            if !isLocked, isElevated || !requiresAdministrator, command.arguments.joined().contains("deletelocalsnapshots") {
                dates.removeAll { command.arguments.joined(separator: " ").contains($0) }
            }
            return dates.joined(separator: "\n") + "\n"
        }
        return AsyncThrowingStream { continuation in
            continuation.yield(.output(Data(output.utf8)))
            continuation.yield(.exit(0))
            continuation.finish()
        }
    }
}
