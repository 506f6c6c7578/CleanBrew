import Foundation

package struct StoredPreferences: Sendable {
    package enum Key {
        package static let dryRun = "dryRun"
        package static let exclusions = "exclusions"
        package static let ignoredFindings = "ignoredFindings"
    }

    package static let applicationIdentifier = "com.pollux.nucleus"

    package let isDryRun: Bool
    package let exclusions: [ExclusionRule]
    package let ignoredFindings: ReviewMemory

    package init(identifier: String = Self.applicationIdentifier) {
        func value(_ key: String) -> Any? { CFPreferencesCopyAppValue(key as CFString, identifier as CFString) }
        isDryRun = value(Key.dryRun) as? Bool ?? false
        exclusions = Self.exclusions(from: value(Key.exclusions))
        ignoredFindings = ReviewMemory(data: value(Key.ignoredFindings) as? Data)
    }

    package static func exclusions(from value: Any?) -> [ExclusionRule] {
        (value as? [String] ?? []).compactMap(ExclusionRule.init)
    }
}
