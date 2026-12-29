import Foundation
@testable import NucleusCore
import Testing
import TestSupport

@Suite struct ArtifactScannerTests {
    private let sandbox: Sandbox

    init() throws {
        sandbox = try Sandbox()
    }

    private func scan(
        _ app: AppIdentity,
        among apps: [AppIdentity] = [],
        casks: [BrewPackage] = [],
        runtime: StubRuntime = StubRuntime()
    ) async -> [String: ArtifactItem] {
        let scanner = ArtifactScanner(
            safety: SafetyGuard(layout: sandbox.layout),
            runtime: runtime,
            hasFullDiskAccess: true
        )
        let items = await scanner.scan(
            app,
            brew: BrewInventory(formulae: [], casks: casks),
            index: OwnershipIndex(applications: apps + [app])
        )
        return Dictionary(uniqueKeysWithValues: items.map { ($0.url.lastPathComponent, $0) })
    }

    private func cask(_ token: String, for app: AppIdentity, paths: [String]) -> BrewPackage {
        BrewPackage(
            kind: .cask, token: token, name: token, installedVersion: "1", latestVersion: "1",
            applicationPaths: [app.bundleURL.path], residualPaths: paths
        )
    }

    @Test func scoresEachKindOfMatch() async throws {
        let app = try sandbox.makeApp("Atelier", identifier: "com.studiox.atelier")
        try sandbox.makeDirectory(sandbox.library("Caches/com.studiox.atelier"))
        try sandbox.makeFile(sandbox.library("Preferences/com.studiox.atelier.plist"))
        try sandbox.makeDirectory(sandbox.library("Application Support/Atelier"))
        try sandbox.makeDirectory(sandbox.library("Application Support/StudioX"))
        try sandbox.makeDirectory(sandbox.library("Caches/com.autre.produit"))

        let items = await scan(app)
        #expect(items["com.studiox.atelier"]?.confidence == .exact)
        #expect(items["com.studiox.atelier.plist"]?.confidence == .exact)
        #expect(items["Atelier"]?.confidence == .probable)
        #expect(items["Atelier"]?.isSelectedByDefault == true)
        #expect(items["StudioX"]?.confidence == .weak)
        #expect(items["StudioX"]?.isSelectedByDefault == false)
        #expect(items["com.autre.produit"] == nil)
    }

    @Test func distinguishesIdentifiersSharingAPrefix() async throws {
        let app = try sandbox.makeApp("AlDente", identifier: "com.house.aldente-pro")
        let variant = try sandbox.makeApp("AlDente Setapp", identifier: "com.house.aldente-pro-setapp")
        try sandbox.makeDirectory(sandbox.library("Caches/com.house.aldente-pro"))
        try sandbox.makeDirectory(sandbox.library("Caches/com.house.aldente-pro-setapp"))

        let items = await scan(app, among: [variant])
        #expect(Set(items.keys) == ["com.house.aldente-pro"])
    }

    @Test func neverClaimsAnotherInstalledApplication() async throws {
        let chrome = try sandbox.makeApp("Navigateur", identifier: "com.moteur.Navigateur")
        let canary = try sandbox.makeApp("Navigateur Canary", identifier: "com.moteur.Navigateur.canary")
        try sandbox.makeDirectory(sandbox.library("Caches/com.moteur.Navigateur.canary"))
        try sandbox.makeDirectory(sandbox.library("Application Support/Moteur"))

        #expect(await scan(chrome, among: [canary]).isEmpty)
        let alone = await scan(chrome)
        #expect(alone["com.moteur.Navigateur.canary"]?.confidence == .weak)
        #expect(alone["Moteur"]?.confidence == .weak)
    }

    @Test func ignoresVendorItemsOfApplicationsInstalledElsewhere() async throws {
        let app = try sandbox.makeApp("Atelier", identifier: "com.studiox.atelier")
        try sandbox.makeDirectory(sandbox.library("Caches/com.studiox.portable"))
        let runtime = StubRuntime(installed: ["com.studiox.portable": [URL(filePath: "/Volumes/USB/Portable.app")]])

        #expect(await scan(app)["com.studiox.portable"]?.confidence == .weak)
        #expect(await scan(app, runtime: runtime)["com.studiox.portable"] == nil)
    }

    @Test func locksItemsOfDuplicateInstallation() async throws {
        let app = try sandbox.makeApp("Atelier", identifier: "com.studiox.atelier")
        let copy = try sandbox.makeApp("Atelier copie", identifier: "com.studiox.atelier")
        try sandbox.makeDirectory(sandbox.library("Caches/com.studiox.atelier"))

        let item = try #require(await scan(app, among: [copy])["com.studiox.atelier"])
        #expect(item.isLocked)
        #expect(!item.isSelectedByDefault)
    }

    @Test func hidesEmbeddedComponentInstalledAsAnApplication() async throws {
        let suite = try sandbox.makeApp("Suite", identifier: "com.studiox.suite", embedded: ["com.studiox.outil"])
        let tool = try sandbox.makeApp("Outil", identifier: "com.studiox.outil")
        try sandbox.makeDirectory(sandbox.library("Caches/com.studiox.outil"))

        #expect(await scan(suite)["com.studiox.outil"]?.confidence == .probable)
        #expect(await scan(suite, among: [tool]).isEmpty)
    }

    @Test func expandsCaskDeclarations() async throws {
        let app = try sandbox.makeApp("Editor", identifier: "com.studiox.editor")
        try sandbox.makeDirectory(sandbox.library("Application Support/Donnees-1"))
        try sandbox.makeDirectory(sandbox.library("Application Support/Donnees-2"))
        try sandbox.makeDirectory(sandbox.layout.home.appending(path: ".editor"))
        try sandbox.makeDirectory(sandbox.layout.home.appending(path: "Documents"))
        let declaration = cask("editor", for: app, paths: [
            "~/Library/Application Support/Donnees-*", "~/.editor", "~/Documents", "~/Library/Application Support/Absent",
        ])

        let items = await scan(app, casks: [declaration])
        #expect(Set(items.keys) == ["Donnees-1", "Donnees-2", ".editor"])
        #expect(items.values.allSatisfy { $0.confidence == .exact && $0.isSelectedByDefault })
    }

    @Test func locksPathsDeclaredByAnotherInstalledCask() async throws {
        let word = try sandbox.makeApp("Texte", identifier: "com.suite.texte")
        let sheet = try sandbox.makeApp("Tableur", identifier: "com.suite.tableur")
        try sandbox.makeDirectory(sandbox.library("Application Support/SuiteCommune"))
        let path = "~/Library/Application Support/SuiteCommune"

        let items = await scan(word, among: [sheet], casks: [
            cask("texte", for: word, paths: [path]), cask("tableur", for: sheet, paths: [path]),
        ])
        #expect(items["SuiteCommune"]?.sharedWith == ["tableur"])
        #expect(items["SuiteCommune"]?.isSelectedByDefault == false)
    }

    @Test func demotesDeclaredVendorItemWhileVendorRemains() async throws {
        let browser = try sandbox.makeApp("Navigateur", identifier: "com.moteur.navigateur")
        let drive = try sandbox.makeApp("Disque", identifier: "com.moteur.disque")
        try sandbox.makeFile(sandbox.library("LaunchAgents/com.moteur.miseajour.plist"))
        let declaration = cask("navigateur", for: browser, paths: ["~/Library/LaunchAgents/com.moteur.miseajour.plist"])

        let shared = await scan(browser, among: [drive], casks: [declaration])
        #expect(shared["com.moteur.miseajour.plist"]?.confidence == .weak)
        #expect(await scan(browser, casks: [declaration])["com.moteur.miseajour.plist"]?.confidence == .exact)
    }

    @Test func matchesLaunchItemsByProgram() async throws {
        let app = try sandbox.makeApp("Atelier", identifier: "com.studiox.atelier")
        try sandbox.makePropertyList(sandbox.library("LaunchAgents/fr.divers.agent.plist"), [
            "Label": "fr.divers.agent", "ProgramArguments": [app.bundleURL.path + "/Contents/MacOS/agent"],
        ])
        try sandbox.makePropertyList(sandbox.library("LaunchAgents/fr.divers.autre.plist"), [
            "Label": "fr.divers.autre", "Program": app.bundleURL.path + "lication/agent",
        ])
        let items = await scan(app)
        #expect(items["fr.divers.agent.plist"]?.evidence == .launchProgram)
        #expect(items["fr.divers.autre.plist"] == nil)
    }

    @Test func ignoresEmbeddedThirdPartyFrameworks() async throws {
        let app = try sandbox.makeApp(
            "Atelier", identifier: "com.studiox.atelier",
            embedded: ["org.sparkle-project.Updater", "com.studiox.atelier.partage"]
        )
        try sandbox.makeDirectory(sandbox.library("Caches/org.sparkle-project.Updater"))
        try sandbox.makeDirectory(sandbox.library("Containers/com.studiox.atelier.partage"))
        #expect(Set(await scan(app).keys) == ["com.studiox.atelier.partage"])
    }

    @Test(arguments: ["Electron", "Helper", "Abc"])
    func ignoresGenericNames(name: String) async throws {
        let app = try sandbox.makeApp(name, identifier: "com.studiox.atelier")
        try sandbox.makeDirectory(sandbox.library("Application Support/\(name)"))
        #expect(await scan(app).isEmpty)
    }

    @Test func refusesAppleApplication() async throws {
        let app = try sandbox.makeApp("Pages", identifier: "com.apple.Pages")
        try sandbox.makeDirectory(sandbox.library("Application Support/Pages"))
        #expect(await scan(app).isEmpty)
    }
}
