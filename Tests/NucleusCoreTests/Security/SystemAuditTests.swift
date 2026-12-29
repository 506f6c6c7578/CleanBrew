import Foundation
@testable import NucleusCore
import SQLite3
import Testing
import TestSupport

@Suite struct SystemAuditTests {
    @Test func parsesThirdPartyExtensionsOnly() throws {
        let output = """
        +    com.aone.keka.Finder(1.6.8)
        \t            Path = /Applications/Keka.app/Contents/PlugIns/Finder.appex
        \t             SDK = com.apple.FinderSync
        \t    Display Name = Keka Finder
        \t     Parent Name = Keka

             com.acme.sync((null))
        \t            Path = /Applications/Acme.app/Contents/PlugIns/Sync.appex
        \t             SDK = com.apple.FinderSync

        -    com.acme.preview(1.0)
        \t            Path = /Applications/Acme.app/Contents/PlugIns/Preview.appex
        \t             SDK = com.apple.quicklook.preview
        \t     Parent Name = Acme

             com.apple.widget(1.0)
        \t            Path = /System/Widget.appex
        \t             SDK = com.apple.widgetkit-extension

         (4 plug-ins)
        """
        let extensions = ExtensionService.parse(output)
        #expect(Set(extensions.map(\.identifier)) == ["com.aone.keka.Finder", "com.acme.sync", "com.acme.preview"])
        #expect(extensions.filter(\.isEnabled).map(\.identifier) == ["com.aone.keka.Finder"])
        let keka = try #require(extensions.first { $0.ownerName == "Keka" })
        #expect(keka.name == "Keka Finder")
        #expect(keka.url.path == "/Applications/Keka.app/Contents/PlugIns/Finder.appex")
    }

    @Test func switchesOnlySupportedExtensions() async throws {
        let runner = RecordingRunner()
        let service = ExtensionService(runner: runner)
        func item(_ kind: AppExtension.Kind, _ identifier: String) -> AppExtension {
            AppExtension(identifier: identifier, name: "x", kind: kind, url: URL(filePath: "/x"), ownerName: nil, isEnabled: true)
        }
        try await service.setEnabled(false, for: item(.finder, "com.acme.sync"))
        #expect(runner.commands.map(\.arguments) == [["-e", "ignore", "-i", "com.acme.sync"]])
        await #expect(throws: ExtensionError.self) { try await service.setEnabled(false, for: item(.safari, "com.acme.safari")) }
        await #expect(throws: ExtensionError.self) { try await service.setEnabled(false, for: item(.finder, "-r")) }
        #expect(runner.commands.count == 1)
    }

    @Test func listsRemovablePlugins() async throws {
        let sandbox = try Sandbox()
        try sandbox.makePropertyList(
            sandbox.library("QuickLook/Acme.qlgenerator/Contents/Info.plist"), ["CFBundleIdentifier": "com.acme.preview"]
        )
        try sandbox.makePropertyList(
            sandbox.library("QuickLook/com.apple.tool.qlgenerator/Contents/Info.plist"), ["CFBundleIdentifier": "com.apple.tool"]
        )
        try sandbox.makeFile(sandbox.library("QuickLook/notes.txt"))
        let plugins = await ExtensionService().plugins(safety: SafetyGuard(layout: sandbox.layout))
        #expect(plugins.map(\.file.url.lastPathComponent) == ["Acme.qlgenerator"])
    }

    @Test func parsesQuarantine() throws {
        let approved = try #require(QuarantineRecord(#"01c1;6ae2f4e1;Homebrew\x20Cask;755D0F84"#))
        #expect(approved.isApproved)
        #expect(approved.agent == "Homebrew Cask")
        #expect(approved.date == Date(timeIntervalSince1970: 0x6AE2_F4E1))
        #expect(try #require(QuarantineRecord("0181;6b2ec9ec;;57BCC515")).isApproved == false)
        #expect(QuarantineRecord("zz;1;x") == nil)
        #expect(QuarantineRecord("") == nil)
    }

    @Test func distinguishesSignatures() throws {
        let sandbox = try Sandbox()
        let unsigned = try sandbox.makeApp("Acme", identifier: "com.acme.app").bundleURL
        #expect(SignatureInspector.signature(of: unsigned).trust == .unsigned)
        #expect(SignatureInspector.integrityProblem(of: unsigned) != nil)
        let system = URL(filePath: "/System/Applications/Calculator.app")
        #expect(SignatureInspector.signature(of: system).trust == .apple)
        #expect(SignatureInspector.integrityProblem(of: system) == nil)
    }

    @Test func readsGrantedPermissions() async throws {
        let sandbox = try Sandbox()
        try makePermissionDatabase(sandbox.library("Application Support/com.apple.TCC/TCC.db"), rows: [
            "('kTCCServiceCamera', 'com.acme.app', 0, 2)", "('kTCCServiceMicrophone', 'com.acme.app', 0, 0)",
            "('kTCCServiceCalendar', 'com.acme.app', 0, 2)",
        ])
        try makePermissionDatabase(sandbox.sharedLibrary("Application Support/com.apple.TCC/TCC.db"), rows: [
            "('kTCCServiceAccessibility', '/usr/bin/true', 1, 2)", "('kTCCServiceScreenCapture', 'com.gone.app', 0, 2)",
        ])
        let runtime = StubRuntime(installed: ["com.acme.app": [URL(filePath: "/Applications/Acme.app")]])
        let audit = try await PrivacyAuditService(layout: sandbox.layout, runtime: runtime).audit()
        let grants = audit.grants
        #expect(audit.hiddenPermissions.isEmpty)
        #expect(Set(grants.map(\.permission)) == [.camera, .accessibility, .screenCapture])
        #expect(grants.first { $0.permission == .camera }?.name == "Acme")
        #expect(grants.first { $0.permission == .screenCapture }?.location == nil)
        #expect(audit.installedGrants(for: .screenCapture).isEmpty)
        #expect(audit.installedGrants(for: .camera).map(\.client) == ["com.acme.app"])
        #expect(audit.leftovers == [PrivacyLeftover(client: "com.gone.app", permissions: [.screenCapture])])
    }

    @Test func readsSystemPermissionsWhenUserDatabaseIsHidden() async throws {
        let sandbox = try Sandbox()
        try FileManager.default.createDirectory(at: sandbox.library("Application Support"), withIntermediateDirectories: true)
        try makePermissionDatabase(sandbox.sharedLibrary("Application Support/com.apple.TCC/TCC.db"), rows: [
            "('kTCCServiceSystemPolicyAllFiles', 'com.acme.app', 0, 2)",
        ])
        let audit = try await PrivacyAuditService(layout: sandbox.layout, runtime: StubRuntime()).audit()
        #expect(audit.grants.map(\.permission) == [.fullDiskAccess])
        #expect(audit.hiddenPermissions == [.camera, .microphone])
    }

    @Test func gathersWhatIsKnownAboutAnApplication() async throws {
        let sandbox = try Sandbox()
        let identity = try sandbox.makeApp("Acme", identifier: "com.acme.app")
        let app = InstalledApp(identity: identity, version: "1", isFromAppStore: false, lastUsed: nil)
        let runtime = StubRuntime(installed: ["com.acme.app": [identity.bundleURL], "com.autre.app": [URL(filePath: "/Applications/Autre.app")]])
        let privacy = PrivacyAuditService(layout: sandbox.layout, runtime: runtime)
        let hidden = await ApplicationTrust.inspect(app, privacy: privacy)
        #expect(hidden.permissions == nil)
        #expect(hidden.signature.trust == .unsigned)
        #expect(hidden.quarantine == nil)

        try FileManager.default.createDirectory(at: sandbox.library("Application Support"), withIntermediateDirectories: true)
        try makePermissionDatabase(sandbox.sharedLibrary("Application Support/com.apple.TCC/TCC.db"), rows: [
            "('kTCCServiceScreenCapture', 'com.acme.app', 0, 2)", "('kTCCServiceSystemPolicyAllFiles', 'com.acme.app', 0, 2)",
            "('kTCCServiceAccessibility', 'com.autre.app', 0, 2)",
        ])
        let readable = await ApplicationTrust.inspect(app, privacy: privacy)
        #expect(readable.permissions == [.fullDiskAccess, .screenCapture])
        #expect(readable.hiddenPermissions == [.camera, .microphone])
    }

    @Test func reportsInaccessiblePermissions() async throws {
        let sandbox = try Sandbox()
        await #expect(throws: PrivacyAuditError.inaccessible) {
            try await PrivacyAuditService(layout: sandbox.layout, runtime: StubRuntime()).audit()
        }
    }

    private func makePermissionDatabase(_ url: URL, rows: [String]) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        var connection: OpaquePointer?
        defer { sqlite3_close(connection) }
        let script = "CREATE TABLE access (service TEXT, client TEXT, client_type INTEGER, auth_value INTEGER);"
            + "INSERT INTO access VALUES " + rows.joined(separator: ",") + ";"
        guard sqlite3_open(url.path, &connection) == SQLITE_OK, sqlite3_exec(connection, script, nil, nil, nil) == SQLITE_OK
        else { throw CocoaError(.fileWriteUnknown) }
    }
}
