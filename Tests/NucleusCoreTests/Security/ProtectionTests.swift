import Foundation
@testable import NucleusCore
import Testing
import TestSupport

@Suite struct ProtectionTests {
    private typealias Service = ProtectionService

    @Test func readsDiskEncryption() {
        #expect(Service.diskEncryption("FileVault is On.").level == .safe)
        #expect(Service.diskEncryption("FileVault is Off.").level == .critical)
        #expect(Service.diskEncryption("FileVault is Off.\nEncryption in progress: Percent completed = 12").level == .information)
        #expect(Service.diskEncryption("").level == .unknown)
    }

    @Test func readsSystemIntegrityAndGatekeeper() {
        #expect(Service.systemIntegrity("System Integrity Protection status: enabled.").level == .safe)
        #expect(Service.systemIntegrity("System Integrity Protection status: disabled.").level == .critical)
        #expect(Service.systemIntegrity("System Integrity Protection status: unknown (Custom Configuration).").level == .critical)
        #expect(Service.applicationControl("assessments enabled").level == .safe)
        #expect(Service.applicationControl("assessments disabled").level == .critical)
        #expect(Service.applicationControl("erreur").level == .unknown)
    }

    @Test func readsFirewallAndScreenLock() {
        #expect(Service.firewall("Firewall is enabled. (State = 1)").level == .safe)
        #expect(Service.firewall("Firewall is blocking all non-essential incoming connections. (State = 2)").level == .safe)
        #expect(Service.firewall("Firewall is disabled. (State = 0)").level == .attention)
        #expect(Service.screenLock("screenLock delay is immediate").level == .safe)
        #expect(Service.screenLock("screenLock delay is 300 seconds").level == .safe)
        #expect(Service.screenLock("screenLock delay is 3600 seconds").level == .attention)
        #expect(Service.screenLock("screenLock is off").level == .critical)
        #expect(Service.screenLock("").level == .unknown)
    }

    @Test func readsUpdates() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let recent: [String: Any] = ["LastSuccessfulDate": now.addingTimeInterval(-86400)]
        let pending: [String: Any] = ["RecommendedUpdates": [["Display Name": "macOS", "Display Version": "27.4"]]]
        #expect(Service.systemUpdates(recent, at: now).level == .safe)
        #expect(Service.systemUpdates(recent.merging(pending) { $1 }, at: now).level == .attention)
        #expect(Service.systemUpdates(recent.merging(pending) { $1 }, at: now).detail.contains("macOS 27.4"))
        #expect(Service.systemUpdates(["LastSuccessfulDate": now.addingTimeInterval(-60 * 86400)], at: now).level == .attention)
        #expect(Service.systemUpdates(recent.merging(["AutomaticCheckEnabled": false]) { $1 }, at: now).level == .attention)
        #expect(Service.systemUpdates([:], at: now).level == .unknown)
        #expect(Service.systemUpdates(nil, at: now).level == .unknown)
        #expect(Service.securityFixes([:]).level == .safe)
        #expect(Service.securityFixes(["CriticalUpdateInstall": false]).level == .attention)
        #expect(Service.securityFixes(nil).level == .unknown)
    }

    @Test func readsRemoteAccessAndBackup() throws {
        let services = "disabled services = {\n\t\t\"com.openssh.sshd\" => enabled\n\t\t\"com.apple.smbd\" => disabled\n\t}"
        #expect(Service.remoteAccess(services).level == .information)
        #expect(Service.remoteAccess(services.replacing("=> enabled", with: "=> disabled")).level == .safe)
        #expect(Service.remoteAccess("").level == .unknown)
        let destinations = try PropertyListSerialization.data(fromPropertyList: ["Destinations": [["Name": "Coffre"]]], format: .xml, options: 0)
        #expect(Service.backup(String(decoding: destinations, as: UTF8.self)).detail.contains("Coffre"))
        #expect(Service.backup("tmutil: No destinations configured.").level == .unknown)
    }

    @Test func readsPreferenceFilesAndNeverChangesAnything() async throws {
        let sandbox = try Sandbox()
        try sandbox.makePropertyList(sandbox.sharedLibrary("Preferences/com.apple.loginwindow.plist"), ["autoLoginUser": "test"])
        try sandbox.makePropertyList(
            sandbox.layout.root.appending(path: "Library/Apple/System/Library/CoreServices/XProtect.bundle/Contents/Info.plist"),
            ["CFBundleShortVersionString": "5310"]
        )
        let runner = RecordingRunner()
        let checks = await ProtectionService(layout: sandbox.layout, runner: runner).checks()
        #expect(Set(checks.map(\.kind)) == Set(ProtectionCheck.Kind.allCases))
        #expect(checks.first { $0.kind == .automaticLogin }?.level == .attention)
        #expect(checks.first { $0.kind == .malwareProtection }?.detail.contains("5310") == true)
        #expect(Set(runner.commands.map(\.arguments)) == [
            ["status"], ["--status"], ["--getglobalstate"], ["-screenLock", "status"], ["print-disabled", "system"], ["destinationinfo", "-X"],
        ])
    }
}
