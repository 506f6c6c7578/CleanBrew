import Foundation

package struct AppIdentity: Hashable, Sendable {
    package let bundleIdentifier: String
    package let displayName: String
    package let names: Set<String>
    package let bundleURL: URL
    package let embeddedIdentifiers: Set<String>
    package let privilegedIdentifiers: Set<String>
    package let applicationGroups: Set<String>
    package let teamIdentifier: String?

    package init(
        bundleIdentifier: String,
        displayName: String,
        names: Set<String>,
        bundleURL: URL,
        embeddedIdentifiers: Set<String> = [],
        privilegedIdentifiers: Set<String> = [],
        applicationGroups: Set<String> = [],
        teamIdentifier: String? = nil
    ) {
        self.bundleIdentifier = bundleIdentifier
        self.displayName = displayName
        self.names = names
        self.bundleURL = bundleURL
        self.embeddedIdentifiers = embeddedIdentifiers
        self.privilegedIdentifiers = privilegedIdentifiers
        self.applicationGroups = applicationGroups
        self.teamIdentifier = teamIdentifier
    }
}

package enum AppSource: Hashable, Sendable {
    case homebrew(token: String)
    case appStore
    case manual

    package var label: String {
        switch self {
        case .homebrew: "Brew"
        case .appStore: "App Store"
        case .manual: String(localized: "Manuelle")
        }
    }
}

package struct InstalledApp: Identifiable, Hashable, Sendable {
    package let identity: AppIdentity
    package let version: String?
    package let isFromAppStore: Bool
    package let lastUsed: Date?
    package var source: AppSource
    package var size: Int64?

    package var id: String { identity.bundleURL.path }

    package init(
        identity: AppIdentity,
        version: String?,
        isFromAppStore: Bool,
        lastUsed: Date?,
        size: Int64? = nil
    ) {
        self.identity = identity
        self.version = version
        self.isFromAppStore = isFromAppStore
        self.lastUsed = lastUsed
        self.size = size
        source = isFromAppStore ? .appStore : .manual
    }
}
