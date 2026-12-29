import Foundation
@testable import NucleusCore
import Testing
import TestSupport

@Suite struct OrphanDetectorTests {
    private static let later = Date.now.addingTimeInterval(90 * 24 * 3600)
    private let sandbox: Sandbox

    init() throws {
        sandbox = try Sandbox()
    }

    private func scan(
        apps: [AppIdentity] = [],
        casks: [BrewPackage] = [],
        runtime: StubRuntime = StubRuntime(),
        now: Date = later
    ) async -> [String: OrphanItem] {
        let detector = OrphanDetector(
            safety: SafetyGuard(layout: sandbox.layout),
            runtime: runtime,
            hasFullDiskAccess: true
        )
        let items = await detector.scan(
            brew: BrewInventory(formulae: [], casks: casks),
            index: OwnershipIndex(applications: apps),
            now: now
        )
        return Dictionary(uniqueKeysWithValues: items.map { ($0.file.url.lastPathComponent, $0) })
    }

    @Test func reportsOnlyUnclaimedIdentifiers() async throws {
        let app = try sandbox.makeApp("Atelier", identifier: "com.studiox.atelier")
        for name in [
            "com.disparu.outil", "com.studiox.atelier", "com.studiox.atelier.module", "com.apple.Safari",
            "org.swift.swiftpm", "Dossier simple", "release-notes.md", "com.disparu",
        ] {
            try sandbox.makeDirectory(sandbox.library("Caches/\(name)"))
        }
        let items = await scan(apps: [app])
        #expect(Set(items.keys) == ["com.disparu.outil"])
        #expect(items["com.disparu.outil"]?.confidence == .probable)
    }

    @Test func doubtsRecentAndVendorItems() async throws {
        let app = try sandbox.makeApp("Atelier", identifier: "com.studiox.atelier")
        try sandbox.makeDirectory(sandbox.library("Caches/com.studiox.ancien"))
        try sandbox.makeDirectory(sandbox.library("Caches/com.disparu.outil"))
        let items = await scan(apps: [app], now: .now)
        #expect(items["com.studiox.ancien"]?.doubt == .vendorInstalled("Atelier"))
        #expect(items["com.disparu.outil"]?.confidence == .weak)
    }

    @Test func respectsApplicationsRegisteredElsewhere() async throws {
        try sandbox.makeDirectory(sandbox.library("Caches/com.externe.outil.cache"))
        let runtime = StubRuntime(installed: ["com.externe.outil": [URL(filePath: "/Volumes/USB/Outil.app")]])
        #expect(await scan(runtime: runtime).isEmpty)
        #expect(await scan().count == 1)
    }

    @Test func linksCachesToEveryPossibleUser() async throws {
        let browser = try sandbox.makeApp("Navigateur", identifier: "com.moteur.navigateur")
        let editor = try sandbox.makeApp("Editeur", identifier: "com.studiox.editeur")
        for name in ["MoteurSoftware/Profil", "StudioX", "outil-inconnu"] {
            try sandbox.makeFile(sandbox.library("Caches/\(name)/donnees"), contents: Data(count: 8192))
        }
        let cask = BrewPackage(
            kind: .cask, token: "navigateur", name: "Navigateur", installedVersion: "1", latestVersion: "1",
            applicationPaths: [browser.bundleURL.path], residualPaths: ["~/Library/Caches/MoteurSoftware/Profil"]
        )
        let items = await CacheInventory(safety: SafetyGuard(layout: sandbox.layout)).scan(
            brew: BrewInventory(formulae: [], casks: [cask]),
            index: OwnershipIndex(applications: [browser, editor])
        )
        let users = Dictionary(uniqueKeysWithValues: items.map { ($0.file.url.lastPathComponent, $0.users) })
        #expect(users == ["MoteurSoftware": [browser], "StudioX": [editor], "outil-inconnu": []])
    }

    @Test func respectsCaskDeclarationsAndActiveLaunchItems() async throws {
        try sandbox.makeDirectory(sandbox.library("Caches/com.declare.outil"))
        try sandbox.makeDirectory(sandbox.library("Caches/com.demon.outil"))
        try sandbox.makePropertyList(sandbox.sharedLibrary("LaunchDaemons/com.demon.outil.plist"), [
            "Label": "com.demon.outil", "Program": "/bin/sh",
        ])
        let cask = BrewPackage(
            kind: .cask, token: "outil", name: "Outil", installedVersion: "1", latestVersion: "1",
            residualPaths: ["~/Library/Caches/com.declare.*"]
        )
        #expect(await scan(casks: [cask]).isEmpty)
    }
}
