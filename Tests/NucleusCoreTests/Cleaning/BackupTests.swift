import Foundation
@testable import NucleusCore
import Testing
import TestSupport

@Suite struct BackupTests {
    private let sandbox: Sandbox
    private let safety: SafetyGuard

    init() throws {
        sandbox = try Sandbox()
        safety = SafetyGuard(layout: sandbox.layout)
    }

    private func makeProject() throws -> URL {
        let project = sandbox.layout.home.appending(path: "Dev/mon site")
        for name in ["package.json", "yarn.lock"] { try sandbox.makeFile(project.appending(path: name)) }
        return try sandbox.makeDirectory(project.appending(path: "node_modules"))
    }

    private func service(excluding excluded: Set<String> = []) -> BackupExclusionService {
        BackupExclusionService(runner: RecordingRunner { command in
            guard command.executable.lastPathComponent == "tmutil" else { return CommandResult(status: 1) }
            let entries: [[String: Any]] = command.arguments.dropFirst(2).map { ["Path": $0, "IsExcluded": excluded.contains($0) ? 1 : 0] }
            return CommandResult(output: (try? PropertyListSerialization.data(fromPropertyList: entries, format: .xml, options: 0)) ?? Data())
        })
    }

    @Test func excludesThenIncludesAFolder() async throws {
        let url = try makeProject()
        let folder = try #require(await service().folders(safety: safety).first { $0.file.url.path == url.path })
        #expect(folder.name == "mon site")
        #expect(folder.status == .included)
        try await service().setExcluded(true, folder, safety: safety)
        let excluded = try #require(await service(excluding: [url.path]).folders(safety: safety).first { $0.id == folder.id })
        #expect(excluded.status == .excluded)
        try await service().setExcluded(false, excluded, safety: safety)
        #expect(try await service().folders(safety: safety).first { $0.id == folder.id }?.status == .included)
    }

    @Test func leavesFoldersManagedByMacOSAlone() async throws {
        let url = try makeProject()
        let folder = try #require(await service(excluding: [url.path]).folders(safety: safety).first { $0.id == url.path })
        #expect(folder.status == .excludedByMacOS)
        await #expect(throws: BackupExclusionError.managedByMacOS) { try await service().setExcluded(false, folder, safety: safety) }
    }

    @Test func refusesAFolderReplacedSinceTheScan() async throws {
        let url = try makeProject()
        let folder = try #require(await service().folders(safety: safety).first { $0.id == url.path })
        try FileManager.default.moveItem(at: url, to: sandbox.layout.home.appending(path: "Dev/ailleurs"))
        try FileManager.default.createSymbolicLink(at: url, withDestinationURL: sandbox.layout.home.appending(path: "Dev/ailleurs"))
        await #expect(throws: SafetyViolation.self) { try await service().setExcluded(true, folder, safety: safety) }
    }

    @Test func reportsAnUnreadableAnswer() async throws {
        try makeProject()
        let service = BackupExclusionService(runner: RecordingRunner { _ in CommandResult(status: 1) })
        await #expect(throws: BackupExclusionError.unavailable) { try await service.folders(safety: safety) }
        #expect(BackupExclusionService.parse(Data("texte".utf8)) == nil)
    }

    @Test func readsDeviceBackups() async throws {
        let folder = sandbox.library("Application Support/MobileSync/Backup")
        let inventory = DeviceBackupInventory(layout: sandbox.layout)
        #expect(try await inventory.backups().isEmpty)
        let backup = folder.appending(path: "0000-1111")
        try sandbox.makePropertyList(backup.appending(path: "Info.plist"), ["Device Name": "iPhone de test", "Product Version": "27.2", "Last Backup Date": Date.now])
        try sandbox.makePropertyList(backup.appending(path: "Manifest.plist"), ["IsEncrypted": true])
        try sandbox.makeDirectory(folder.appending(path: "incomplete"))
        try sandbox.makeFile(folder.appending(path: ".DS_Store"))
        let backups = try await inventory.backups()
        #expect(backups.count == 2)
        let device = try #require(backups.first { $0.deviceName != nil })
        #expect(device.deviceName == "iPhone de test" && device.isEncrypted && device.date != nil && device.size > 0)
    }

    @Test func explainsAnInaccessibleBackupFolder() async throws {
        let folder = try sandbox.makeDirectory(sandbox.library("Application Support/MobileSync/Backup"))
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: folder.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path) }
        await #expect(throws: DeviceBackupError.inaccessible) { try await DeviceBackupInventory(layout: sandbox.layout).backups() }
    }
}
