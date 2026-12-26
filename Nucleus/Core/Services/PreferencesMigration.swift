import Foundation

package struct PreferencesMigration: Sendable {
    package static let fromCleanBrew = PreferencesMigration(source: "com.pollux.CleanBrew", destination: StoredPreferences.applicationIdentifier)

    let source: String
    let destination: String

    package func run(in defaults: UserDefaults = .standard, bundleIdentifier: String? = Bundle.main.bundleIdentifier) {
        guard bundleIdentifier == destination,
              let previous = defaults.persistentDomain(forName: source), !previous.isEmpty else { return }
        let current = defaults.persistentDomain(forName: destination) ?? [:]
        defaults.setPersistentDomain(previous.merging(current) { _, value in value }, forName: destination)
        defaults.removePersistentDomain(forName: source)
    }
}
