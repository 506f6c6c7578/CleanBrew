import Foundation
@testable import NucleusCore
import Testing
import TestSupport

@Suite struct HostsTests {
    private static let text = """
    ##
    # Host Database
    # localhost is used to configure the loopback interface
    ##
    127.0.0.1\tlocalhost
    255.255.255.255\tbroadcasthost
    ::1             localhost
    #10.0.0.4 nas.local # NAS
    192.168.1.5 site.test www.site.test

    """

    @Test func readsEntriesWithoutChangingText() {
        let file = HostsFile(text: Self.text)
        #expect(file.text == Self.text)
        #expect(file.entries.map(\.address) == ["127.0.0.1", "255.255.255.255", "::1", "10.0.0.4", "192.168.1.5"])
        #expect(file.entries.map(\.isEnabled) == [true, true, true, false, true])
        #expect(file.entries.map(\.isProtected) == [true, true, true, false, false])
        #expect(file.entries[3].names == ["nas.local"])
    }

    @Test func togglesOnlyUnprotectedEntries() {
        var file = HostsFile(text: Self.text)
        file.setEnabled(false, file.entries)
        #expect(file.entries.map(\.isEnabled) == [true, true, true, false, false])
        #expect(file.text.contains("# 192.168.1.5 site.test www.site.test"))
        file.setEnabled(true, file.entries)
        #expect(file.text.contains("\n10.0.0.4 nas.local # NAS\n192.168.1.5 site.test www.site.test\n"))
        #expect(file.text.contains("# Host Database"))
    }

    @Test func managesProfiles() throws {
        var file = HostsFile(text: Self.text)
        file.add(HostsFile.additions(from: "0.0.0.0 ads.example\n0.0.0.0 track.example"), profile: "Blocage pubs")
        file.add(HostsFile.additions(from: "0.0.0.0 more.example"), profile: "Blocage pubs")
        var profile = try #require(file.profiles.first)
        #expect(file.profiles.count == 1)
        #expect(profile.entries.map(\.names) == [["ads.example"], ["track.example"], ["more.example"]])
        #expect(profile.isEnabled)
        file.setEnabled(false, profile.entries)
        profile = try #require(file.profiles.first)
        #expect(!profile.isEnabled)
        file.removeProfile("Blocage pubs")
        #expect(file.text == Self.text)
    }

    @Test func removesOnlyUnprotectedEntries() {
        var file = HostsFile(text: Self.text)
        file.remove(file.entries)
        #expect(file.entries.map(\.names) == [["localhost"], ["broadcasthost"], ["localhost"]])
    }

    @Test func readsLargeBlockLists() {
        let text = (0 ..< 100_000).map { "0.0.0.0 host-\($0).example.test" }.joined(separator: "\n")
        let start = ContinuousClock.now
        var hosts = HostsFile(text: text)
        hosts.setEnabled(false, [hosts.entries[50_000]])
        #expect(ContinuousClock.now - start < .seconds(5))
        #expect(hosts.entries.count == 100_000)
        #expect(!hosts.entries[50_000].isEnabled)
    }

    @Test func rejectsInvalidLines() {
        let additions = HostsFile.additions(from: """
        # commentaire
        10.0.0.1 valid.test
        10.0.0.256 invalid.test
        10.0.0.1
        10.0.0.1 bad;name
        127.0.0.1 localhost
        fe80::1%lo0 link.test
        """)
        #expect(additions.lines == ["10.0.0.1 valid.test", "fe80::1%lo0 link.test"])
        #expect(additions.rejected == ["10.0.0.256 invalid.test", "10.0.0.1", "10.0.0.1 bad;name", "127.0.0.1 localhost"])
        #expect(!HostsFile.isValid(profileName: "a\nb"))
        #expect(!HostsFile.isValid(profileName: " "))
        #expect(HostsFile.isValid(profileName: "Travail"))
    }
}

@Suite struct ConfigurationTests {
    private let sandbox: Sandbox
    private let original = "127.0.0.1 localhost\n10.0.0.1 a.test\n"

    init() throws {
        sandbox = try Sandbox()
        try sandbox.makeFile(sandbox.layout.hostsFile, contents: Data(original.utf8))
    }

    @Test func editsAndRestoresHosts() async throws {
        let service = ConfigurationService(layout: sandbox.layout, runner: HostsAdministrator())
        let hosts = try await service.hosts()
        var updated = hosts
        updated.setEnabled(false, hosts.entries)

        try await service.replace(hosts, with: updated, detail: "test", dryRun: true)
        #expect(try content() == original)
        #expect(await service.changes().isEmpty)

        try await service.replace(hosts, with: updated, detail: "test", dryRun: false)
        #expect(try content() == updated.text)
        let change = try #require(await service.changes().first)
        #expect(!change.isUndone)

        try await service.undo(change, dryRun: true)
        #expect(try content() == updated.text)
        try await service.undo(change, dryRun: false)
        #expect(try content() == original)
        #expect(await service.changes().first?.isUndone == true)
        #expect(backups().map(\.pathExtension) == ["bak"])
    }

    @Test func refusesHostsChangedMeanwhile() async throws {
        let service = ConfigurationService(layout: sandbox.layout, runner: HostsAdministrator())
        let hosts = try await service.hosts()
        var updated = hosts
        updated.setEnabled(false, hosts.entries)
        try Data("10.0.0.9 other.test\n".utf8).write(to: sandbox.layout.hostsFile)
        await #expect(throws: ConfigurationError.changed) { try await service.replace(hosts, with: updated, detail: "", dryRun: false) }
        #expect(try content() == "10.0.0.9 other.test\n")
        #expect(await service.changes().isEmpty)
    }

    @Test func refusesToUndoOverNewerContent() async throws {
        let service = ConfigurationService(layout: sandbox.layout, runner: HostsAdministrator())
        let hosts = try await service.hosts()
        var updated = hosts
        updated.setEnabled(false, hosts.entries)
        try await service.replace(hosts, with: updated, detail: "", dryRun: false)
        let change = try #require(await service.changes().first)
        try Data("10.0.0.9 other.test\n".utf8).write(to: sandbox.layout.hostsFile)
        await #expect(throws: ConfigurationError.changed) { try await service.undo(change, dryRun: false) }
        try Data(updated.text.utf8).write(to: sandbox.layout.hostsFile)
        try Data("altered".utf8).write(to: try #require(backups().first))
        await #expect(throws: ConfigurationError.backupMissing) { try await service.undo(change, dryRun: false) }
        #expect(try content() == updated.text)
    }

    @Test func refusesReplacedCopy() async throws {
        let backups = sandbox.layout.dataFolder.appending(path: "Backups")
        let secret = try sandbox.makeFile(sandbox.layout.home.appending(path: "secret"))
        let administrator = HostsAdministrator { _ in
            for staged in FileInspector.children(of: backups) where staged.pathExtension.isEmpty {
                try? FileManager.default.removeItem(at: staged)
                try? FileManager.default.createSymbolicLink(at: staged, withDestinationURL: secret)
            }
        }
        let service = ConfigurationService(layout: sandbox.layout, runner: administrator)
        let hosts = try await service.hosts()
        var updated = hosts
        updated.setEnabled(false, hosts.entries)
        await #expect(throws: AdministratorError.self) { try await service.replace(hosts, with: updated, detail: "", dryRun: false) }
        #expect(try content() == original)
        #expect(await service.changes().isEmpty)
        #expect(FileInspector.children(of: backups).isEmpty)
    }

    @Test func recordsUndoWhenReloadFails() async throws {
        let agent = try sandbox.makePropertyList(sandbox.library("LaunchAgents/com.acme.agent.plist"), ["Label": "com.acme.agent"])
        let runner = RecordingRunner { command in
            command.arguments == ["list"] ? CommandResult(output: Data("PID\tStatus\tLabel\n1\t0\tcom.acme.agent\n".utf8)) : CommandResult(status: 1)
        }
        let service = ConfigurationService(layout: sandbox.layout, runner: runner)
        let item = try item(at: agent, .userAgent)
        let configuration = try service.configuration(of: item)
        var schedule = configuration.schedule
        schedule.runsAtLoad = true
        let updated = try #require(configuration.updating(schedule))
        await #expect(throws: LaunchItemError.self) { try await service.replace(configuration, with: updated, of: item, dryRun: false) }
        let change = try #require(await service.changes().first)
        await #expect(throws: LaunchItemError.self) { try await service.undo(change, dryRun: false) }
        #expect(await service.changes().first?.isUndone == true)
        #expect(try Data(contentsOf: agent) == configuration.contents)
    }

    @Test func forgetsCancelledChange() async throws {
        let runner = RecordingRunner { _ in CommandResult(error: Data("execution error: (-128)".utf8), status: 1) }
        let service = ConfigurationService(layout: sandbox.layout, runner: runner)
        let hosts = try await service.hosts()
        var updated = hosts
        updated.setEnabled(false, hosts.entries)
        await #expect(throws: AdministratorError.cancelled) { try await service.replace(hosts, with: updated, detail: "", dryRun: false) }
        #expect(try content() == original)
        #expect(await service.changes().isEmpty)
        #expect(backups().isEmpty)
    }

    @Test func editsUserAgentOnly() async throws {
        let agent = try sandbox.makePropertyList(
            sandbox.library("LaunchAgents/com.acme.agent.plist"), ["Label": "com.acme.agent", "ProgramArguments": ["/bin/true"], "StartInterval": 60]
        )
        let service = ConfigurationService(layout: sandbox.layout, runner: RecordingRunner())
        let item = try item(at: agent, .userAgent)
        #expect(service.canEdit(item))
        let shared = try sandbox.makePropertyList(sandbox.sharedLibrary("LaunchDaemons/com.acme.daemon.plist"), ["Label": "com.acme.daemon"])
        #expect(!service.canEdit(try self.item(at: shared, .daemon)))

        let configuration = try service.configuration(of: item)
        var schedule = configuration.schedule
        schedule.interval = 3600
        schedule.runsAtLoad = true
        let updated = try #require(configuration.updating(schedule))
        try await service.replace(configuration, with: updated, of: item, dryRun: false)
        let values = try #require(BundleReader.propertyList(at: agent))
        #expect(values["StartInterval"] as? Int == 3600)
        #expect(values["RunAtLoad"] as? Bool == true)
        #expect(values["ProgramArguments"] as? [String] == ["/bin/true"])
        try await service.undo(try #require(await service.changes().first), dryRun: false)
        #expect(try Data(contentsOf: agent) == configuration.contents)
    }

    @Test func explainsSchedules() {
        #expect(LaunchSchedule([:]).explanations.count == 1)
        let schedule = LaunchSchedule([
            "RunAtLoad": true, "KeepAlive": ["SuccessfulExit": false], "StartInterval": 300,
            "StartCalendarInterval": [["Hour": 9, "Minute": 5, "Weekday": 1], ["Minute": 15]], "WatchPaths": ["/tmp/x"], "MachServices": ["a": true],
        ])
        #expect(schedule.keepAlive == .conditional)
        #expect(schedule.explanations.count == 7)
        #expect(schedule.explanations.contains { $0.contains("09:05") })
        #expect(LaunchSchedule(["KeepAlive": true]).keepAlive == .always)
        #expect(LaunchSchedule(["KeepAlive": false]).keepAlive == .never)
    }

    private func item(at url: URL, _ domain: LaunchItem.Domain) throws -> LaunchItem {
        let fingerprint = try #require(FileInspector.fingerprint(of: url.path))
        return LaunchItem(
            file: CleanableFile(url: url, fingerprint: fingerprint, scope: .libraryEntry), label: "com.acme.agent", domain: domain,
            program: nil, isProgramMissing: false, ownerName: nil, isEnabled: true, isLoaded: false
        )
    }

    private func content() throws -> String { try String(contentsOf: sandbox.layout.hostsFile, encoding: .utf8) }

    private func backups() -> [URL] { FileInspector.children(of: sandbox.layout.dataFolder.appending(path: "Backups")) }
}

private struct HostsAdministrator: CommandRunning {
    var interference: @Sendable (Command) -> Void = { _ in }

    func events(for command: Command) -> AsyncThrowingStream<CommandEvent, any Error> {
        interference(command)
        let copy = command.arguments[3].components(separatedBy: " && ")[0]
        return ProcessRunner().events(for: Command(executable: URL(filePath: "/bin/sh"), arguments: ["-c", copy]))
    }
}
