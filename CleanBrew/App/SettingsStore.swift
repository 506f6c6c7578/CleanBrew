import CleanBrewCore
import Foundation
import Observation

@MainActor
@Observable
final class SettingsStore {
    private enum Key {
        static let dryRun = "dryRun"
        static let usesHomebrewZap = "usesHomebrewZap"
        static let watchesRemovals = "watchesRemovals"
        static let exclusions = "exclusions"
    }

    var isDryRun: Bool { didSet { defaults.set(isDryRun, forKey: Key.dryRun) } }
    var usesHomebrewZap: Bool { didSet { defaults.set(usesHomebrewZap, forKey: Key.usesHomebrewZap) } }
    var watchesRemovals: Bool { didSet { defaults.set(watchesRemovals, forKey: Key.watchesRemovals) } }
    private(set) var exclusions: [ExclusionRule] {
        didSet { defaults.set(exclusions.map(\.value), forKey: Key.exclusions) }
    }

    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        defaults.register(defaults: [Key.watchesRemovals: true])
        isDryRun = defaults.bool(forKey: Key.dryRun)
        usesHomebrewZap = defaults.bool(forKey: Key.usesHomebrewZap)
        watchesRemovals = defaults.bool(forKey: Key.watchesRemovals)
        exclusions = (defaults.stringArray(forKey: Key.exclusions) ?? []).compactMap(ExclusionRule.init)
    }

    var cleaningOptions: CleaningOptions {
        CleaningOptions(dryRun: isDryRun, usesHomebrewZap: usesHomebrewZap)
    }

    func addExclusion(_ value: String) -> Bool {
        guard let rule = ExclusionRule(value) else { return false }
        if !exclusions.contains(rule) { exclusions.append(rule) }
        return true
    }

    func removeExclusion(_ rule: ExclusionRule) {
        exclusions.removeAll { $0 == rule }
    }
}
