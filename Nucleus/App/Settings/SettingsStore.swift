import Foundation
import NucleusCore
import Observation

@MainActor
@Observable
final class SettingsStore {
    private enum Key {
        static let usesHomebrewZap = "usesHomebrewZap"
        static let watchesRemovals = "watchesRemovals"
        static let remindsProjects = "remindsProjects"
        static let lastProjectReminder = "lastProjectReminder"
        static let storageTab = "storageTab"
        static let tracksCapacity = "tracksCapacity"
        static let keyboardCleaningLimit = "keyboardCleaningLimit"
        static let theme = "theme"
        static let opensReducedAtLogin = "opensReducedAtLogin"
        static let hiddenSections = "hiddenSections"
        static let collapsedGroups = "collapsedGroups"
        static let reviewSchedule = "reviewSchedule"
        static let packageSchedule = "packageSchedule"
        static let lastPackageCheck = "lastPackageCheck"
        static let announcedPackages = "announcedPackages"
        static let lastReview = "lastReview"
        static let seenFindings = "seenFindings"
    }

    var isDryRun: Bool { didSet { defaults.set(isDryRun, forKey: StoredPreferences.Key.dryRun) } }
    var usesHomebrewZap: Bool { didSet { defaults.set(usesHomebrewZap, forKey: Key.usesHomebrewZap) } }
    var watchesRemovals: Bool { didSet { defaults.set(watchesRemovals, forKey: Key.watchesRemovals) } }
    var remindsProjects: Bool { didSet { defaults.set(remindsProjects, forKey: Key.remindsProjects) } }
    var lastProjectReminder: Date? { didSet { defaults.set(lastProjectReminder, forKey: Key.lastProjectReminder) } }
    var reviewSchedule: CheckSchedule { didSet { defaults.set(reviewSchedule.rawValue, forKey: Key.reviewSchedule) } }
    var packageSchedule: CheckSchedule { didSet { defaults.set(packageSchedule.rawValue, forKey: Key.packageSchedule) } }
    var lastPackageCheck: Date? { didSet { defaults.set(lastPackageCheck, forKey: Key.lastPackageCheck) } }
    private(set) var announcedPackages: ReviewMemory { didSet { defaults.set(announcedPackages.data, forKey: Key.announcedPackages) } }
    private(set) var lastReview: Date? { didSet { defaults.set(lastReview, forKey: Key.lastReview) } }
    private(set) var seenFindings: ReviewMemory? { didSet { defaults.set(seenFindings?.data, forKey: Key.seenFindings) } }
    private(set) var ignoredFindings: ReviewMemory {
        didSet { defaults.set(ignoredFindings.data, forKey: StoredPreferences.Key.ignoredFindings) }
    }
    var storageTab: StorageTab { didSet { defaults.set(storageTab.rawValue, forKey: Key.storageTab) } }
    var tracksCapacity: Bool { didSet { defaults.set(tracksCapacity, forKey: Key.tracksCapacity) } }
    var keyboardCleaningLimit: KeyboardCleaningLimit {
        didSet { defaults.set(keyboardCleaningLimit.rawValue, forKey: Key.keyboardCleaningLimit) }
    }
    var opensReducedAtLogin: Bool { didSet { defaults.set(opensReducedAtLogin, forKey: Key.opensReducedAtLogin) } }
    var theme: AppTheme {
        didSet {
            defaults.set(theme.rawValue, forKey: Key.theme)
            theme.apply()
        }
    }
    private(set) var hiddenSections: Set<AppSection> {
        didSet { defaults.set(hiddenSections.map(\.rawValue).sorted(), forKey: Key.hiddenSections) }
    }
    private(set) var collapsedGroups: Set<AppSectionGroup> {
        didSet { defaults.set(collapsedGroups.map(\.rawValue).sorted(), forKey: Key.collapsedGroups) }
    }
    var language: AppLanguage? {
        didSet {
            if let language {
                defaults.set([language.rawValue], forKey: AppLanguage.preferenceKey)
            } else {
                defaults.removeObject(forKey: AppLanguage.preferenceKey)
            }
        }
    }
    private(set) var exclusions: [ExclusionRule] {
        didSet { defaults.set(exclusions.map(\.value), forKey: StoredPreferences.Key.exclusions) }
    }

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let launchLanguage: AppLanguage?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        defaults.register(defaults: [Key.watchesRemovals: true, Key.opensReducedAtLogin: true])
        isDryRun = defaults.bool(forKey: StoredPreferences.Key.dryRun)
        usesHomebrewZap = defaults.bool(forKey: Key.usesHomebrewZap)
        watchesRemovals = defaults.bool(forKey: Key.watchesRemovals)
        remindsProjects = defaults.bool(forKey: Key.remindsProjects)
        lastProjectReminder = defaults.object(forKey: Key.lastProjectReminder) as? Date
        reviewSchedule = defaults.string(forKey: Key.reviewSchedule).flatMap(CheckSchedule.init) ?? .never
        packageSchedule = defaults.string(forKey: Key.packageSchedule).flatMap(CheckSchedule.init) ?? .never
        lastPackageCheck = defaults.object(forKey: Key.lastPackageCheck) as? Date
        announcedPackages = ReviewMemory(data: defaults.data(forKey: Key.announcedPackages))
        lastReview = defaults.object(forKey: Key.lastReview) as? Date
        seenFindings = defaults.data(forKey: Key.seenFindings).map(ReviewMemory.init)
        ignoredFindings = ReviewMemory(data: defaults.data(forKey: StoredPreferences.Key.ignoredFindings))
        storageTab = defaults.string(forKey: Key.storageTab).flatMap(StorageTab.init) ?? .summary
        tracksCapacity = defaults.bool(forKey: Key.tracksCapacity)
        keyboardCleaningLimit = KeyboardCleaningLimit(rawValue: defaults.integer(forKey: Key.keyboardCleaningLimit)) ?? .fiveMinutes
        opensReducedAtLogin = defaults.bool(forKey: Key.opensReducedAtLogin)
        theme = defaults.string(forKey: Key.theme).flatMap(AppTheme.init) ?? .system
        hiddenSections = Set((defaults.stringArray(forKey: Key.hiddenSections) ?? []).compactMap(AppSection.init).filter(\.canBeHidden))
        collapsedGroups = Set((defaults.stringArray(forKey: Key.collapsedGroups) ?? []).compactMap(AppSectionGroup.init))
        launchLanguage = AppLanguage.chosen(in: Bundle.main.bundleIdentifier.flatMap(defaults.persistentDomain))
        language = launchLanguage
        exclusions = StoredPreferences.exclusions(from: defaults.object(forKey: StoredPreferences.Key.exclusions))
    }

    var cleaningOptions: CleaningOptions {
        CleaningOptions(dryRun: isDryRun, usesHomebrewZap: usesHomebrewZap)
    }

    var needsRelaunchForLanguage: Bool {
        guard let language else { return launchLanguage != nil }
        return language != AppLanguage.displayed
    }

    func isVisible(_ section: AppSection) -> Bool { !hiddenSections.contains(section) }

    func setVisible(_ isVisible: Bool, _ section: AppSection) {
        guard section.canBeHidden else { return }
        if isVisible { hiddenSections.remove(section) } else { hiddenSections.insert(section) }
    }

    func isExpanded(_ group: AppSectionGroup) -> Bool { !collapsedGroups.contains(group) }

    func setExpanded(_ isExpanded: Bool, _ group: AppSectionGroup) {
        if isExpanded { collapsedGroups.remove(group) } else { collapsedGroups.insert(group) }
    }

    func ignore(_ finding: ReviewFinding) {
        ignoredFindings.add(finding)
    }

    func stopIgnoring(_ subject: ReviewFinding.Subject) {
        ignoredFindings.remove(subject)
    }

    func remember(_ review: Review) {
        lastReview = review.date
        seenFindings = (seenFindings ?? ReviewMemory()).updated(with: review)
    }

    func announce(_ packages: [ReviewFinding]) -> [ReviewFinding] {
        let new = announcedPackages.split(ignoredFindings.split(packages).new).new
        var memory = ReviewMemory()
        packages.forEach { memory.add($0) }
        announcedPackages = memory
        return new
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
