import Foundation
@testable import NucleusCore
import Testing
import TestSupport

@Suite struct SafetyGuardTests {
    private let sandbox: Sandbox
    private let safety: SafetyGuard

    init() throws {
        sandbox = try Sandbox()
        safety = SafetyGuard(layout: sandbox.layout)
    }

    @Test(arguments: ["/System/Library/Fonts", "/usr/local/bin/brew", "/bin/sh", "/sbin/mount", "/usr", "/SYSTEM/Library"])
    func refusesSystemPaths(path: String) {
        for scope in [CleaningScope.application, .libraryEntry, .declaredPath] {
            #expect(throws: SafetyViolation.systemPath) { try safety.validateLocation(path, scope: scope) }
        }
    }

    @Test(arguments: [
        "Caches/com.apple.Safari", "Preferences/com.apple.finder.plist", "Group Containers/group.com.apple.notes",
        "Group Containers/243LU875E5.groups.com.apple.podcasts", "Containers/COM.APPLE.mail",
        "Application Support/com.apple.sharedfilelist/com.hnc.Discord.sfl3",
    ])
    func refusesAppleComponents(path: String) {
        for scope in [CleaningScope.libraryEntry, .declaredPath] {
            #expect(throws: SafetyViolation.appleComponent) {
                try safety.validateLocation(sandbox.library(path).path, scope: scope)
            }
        }
    }

    @Test(arguments: ["Application Support/Arc", "Caches/go", "Preferences/abc.plist"])
    func refusesShortIdentifiers(path: String) {
        #expect(throws: SafetyViolation.identifierTooShort) {
            try safety.validateLocation(sandbox.library(path).path, scope: .libraryEntry)
        }
    }

    @Test(arguments: [
        "Library/Keychains/login.keychain-db", "Library/Mobile Documents/com.editeur.app", "Library/Caches", "Library/Mail/V10",
        ".ssh/config", ".config", ".local/share", ".gnupg/pubring.kbx", "Library/Application Support/AddressBook",
        "Library/Application Support/CrashReporter", "Library/Application Support/CleanBrew",
        "Library/Caches/com.pollux.nucleus", "Library/Caches/com.pollux.CleanBrew",
    ])
    func refusesSensitiveDeclaredPaths(path: String) {
        #expect(throws: SafetyViolation.protectedEntry) {
            try safety.validateLocation(sandbox.layout.home.appending(path: path).path, scope: .declaredPath)
        }
    }

    @Test(arguments: ["Documents/projet", "Desktop/fichier.txt", "Pictures/Photos.photoslibrary"])
    func refusesPersonalFolders(path: String) {
        #expect(throws: SafetyViolation.outsideAllowedLocations) {
            try safety.validateLocation(sandbox.layout.home.appending(path: path).path, scope: .declaredPath)
        }
    }

    @Test(arguments: ["/../Documents", "/Library/Caches/../../Documents/x", "/Library//Caches/com.a.b", "relatif/chemin", "/a\0b"])
    func refusesMalformedPaths(suffix: String) {
        let path = suffix.hasPrefix("/") ? sandbox.layout.home.path + suffix : suffix
        #expect(throws: SafetyViolation.malformedPath) { try safety.validateLocation(path, scope: .declaredPath) }
    }

    @Test func acceptsOnlyDirectLibraryChildren() throws {
        try safety.validateLocation(sandbox.library("Caches/com.editeur.app").path, scope: .libraryEntry)
        #expect(throws: SafetyViolation.outsideAllowedLocations) {
            try safety.validateLocation(sandbox.library("Caches/com.editeur.app/interne").path, scope: .libraryEntry)
        }
    }

    @Test func acceptsDeclaredHomeFolder() throws {
        let folder = try sandbox.makeDirectory(sandbox.layout.home.appending(path: ".vscode"))
        _ = try safety.cleanableFile(at: folder, scope: .declaredPath)
    }

    @Test func refusesHomeConfigurationFile() throws {
        let file = try sandbox.makeFile(sandbox.layout.home.appending(path: ".zshrc"))
        #expect(throws: SafetyViolation.protectedEntry) { try safety.cleanableFile(at: file, scope: .declaredPath) }
    }

    @Test func refusesSymbolicLink() throws {
        let documents = try sandbox.makeDirectory(sandbox.layout.home.appending(path: "Documents"))
        let link = sandbox.library("Caches/com.editeur.app")
        try FileManager.default.createDirectory(at: link.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: documents)
        #expect(throws: SafetyViolation.symbolicLink) { try safety.cleanableFile(at: link, scope: .libraryEntry) }
    }

    @Test func refusesPathThroughSymbolicLink() throws {
        let documents = sandbox.layout.home.appending(path: "Documents")
        try sandbox.makeDirectory(documents.appending(path: "com.editeur.app"))
        try sandbox.makeDirectory(sandbox.library("Logs"))
        try FileManager.default.createSymbolicLink(at: sandbox.library("Caches"), withDestinationURL: documents)
        #expect(throws: SafetyViolation.redirectedPath) {
            try safety.cleanableFile(at: sandbox.library("Caches/com.editeur.app"), scope: .libraryEntry)
        }
    }

    @Test func refusesItemReplacedSinceScan() throws {
        let url = try sandbox.makeDirectory(sandbox.library("Caches/com.editeur.app"))
        let file = try safety.cleanableFile(at: url, scope: .libraryEntry)
        try FileManager.default.moveItem(at: url, to: sandbox.library("Caches/ancien-dossier"))
        try sandbox.makeDirectory(url)
        #expect(throws: SafetyViolation.replacedSinceScan) { try safety.validate(file) }
    }

    @Test func refusesAppleApplication() throws {
        let app = try sandbox.makeApp("Pages", identifier: "com.apple.iWork.Pages")
        #expect(throws: SafetyViolation.appleComponent) { try safety.cleanableFile(at: app.bundleURL, scope: .application) }
    }

    @Test func refusesNestedApplication() {
        let path = sandbox.layout.root.appending(path: "Applications/Suite.app/Contents/Interne.app").path
        #expect(throws: SafetyViolation.outsideAllowedLocations) { try safety.validateLocation(path, scope: .application) }
    }

    @Test(arguments: ["com.editeur", "com.editeur.app", "~/Library/Caches/com.editeur.app", "~/Library/Caches/"])
    func appliesUserExclusions(value: String) throws {
        let rule = try #require(ExclusionRule(value))
        let safety = SafetyGuard(layout: sandbox.layout, exclusions: [rule])
        #expect(throws: SafetyViolation.excludedByUser) {
            try safety.validateLocation(sandbox.library("Caches/com.editeur.app").path, scope: .libraryEntry)
        }
        try safety.validateLocation(sandbox.library("Logs/com.editeurs.app").path, scope: .libraryEntry)
    }
}
