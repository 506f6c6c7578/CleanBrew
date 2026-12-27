import Foundation
import os
import Testing
@testable import NucleusCore

struct PreferencesMigrationTests {
    private let defaults = InMemoryDefaults()
    private let migration = PreferencesMigration.fromCleanBrew

    @Test func movesPreferences() {
        defaults.setPersistentDomain(["dryRun": true, "exclusions": ["com.editeur.app"]], forName: migration.source)
        migration.run(in: defaults, bundleIdentifier: "com.pollux.nucleus")
        let moved = defaults.persistentDomain(forName: migration.destination)
        #expect(moved?["dryRun"] as? Bool == true)
        #expect(moved?["exclusions"] as? [String] == ["com.editeur.app"])
        #expect(defaults.persistentDomain(forName: migration.source) == nil)
    }

    @Test func keepsNewerPreferences() {
        defaults.setPersistentDomain(["dryRun": true, "watchesRemovals": false], forName: migration.source)
        defaults.setPersistentDomain(["dryRun": false], forName: migration.destination)
        migration.run(in: defaults, bundleIdentifier: migration.destination)
        let merged = defaults.persistentDomain(forName: migration.destination)
        #expect(merged?["dryRun"] as? Bool == false)
        #expect(merged?["watchesRemovals"] as? Bool == false)
    }

    @Test(arguments: [nil, "com.editeur.autre"])
    func ignoresOtherBundles(bundleIdentifier: String?) {
        defaults.setPersistentDomain(["dryRun": true], forName: migration.source)
        migration.run(in: defaults, bundleIdentifier: bundleIdentifier)
        #expect(defaults.persistentDomain(forName: migration.source)?["dryRun"] as? Bool == true)
        #expect(defaults.persistentDomain(forName: migration.destination) == nil)
    }
}

private final class InMemoryDefaults: UserDefaults {
    private let domains = OSAllocatedUnfairLock<[String: [String: Any]]>(uncheckedState: [:])

    override func persistentDomain(forName domainName: String) -> [String: Any]? {
        domains.withLockUnchecked { $0[domainName] }
    }

    override func setPersistentDomain(_ domain: [String: Any], forName domainName: String) {
        domains.withLockUnchecked { $0[domainName] = domain }
    }

    override func removePersistentDomain(forName domainName: String) {
        domains.withLockUnchecked { $0[domainName] = nil }
    }
}
