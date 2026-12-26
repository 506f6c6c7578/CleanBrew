import Foundation

package struct BrewPackage: Identifiable, Hashable, Sendable {
    package enum Kind: String, Sendable {
        case formula
        case cask
    }

    package let kind: Kind
    package let token: String
    package let name: String
    package let summary: String?
    package let homepage: URL?
    package let installedVersion: String
    package let latestVersion: String
    package let isOutdated: Bool
    package let isPinned: Bool
    package let isDeprecated: Bool
    package let isInstalledOnRequest: Bool
    package let dependencies: [String]
    package let applicationPaths: [String]
    package let bundleIdentifiers: Set<String>
    package let residualPaths: [String]

    package var id: String { "\(kind.rawValue):\(token)" }

    package init(
        kind: Kind,
        token: String,
        name: String,
        summary: String? = nil,
        homepage: URL? = nil,
        installedVersion: String,
        latestVersion: String,
        isOutdated: Bool = false,
        isPinned: Bool = false,
        isDeprecated: Bool = false,
        isInstalledOnRequest: Bool = true,
        dependencies: [String] = [],
        applicationPaths: [String] = [],
        bundleIdentifiers: Set<String> = [],
        residualPaths: [String] = []
    ) {
        self.kind = kind
        self.token = token
        self.name = name
        self.summary = summary
        self.homepage = homepage
        self.installedVersion = installedVersion
        self.latestVersion = latestVersion
        self.isOutdated = isOutdated
        self.isPinned = isPinned
        self.isDeprecated = isDeprecated
        self.isInstalledOnRequest = isInstalledOnRequest
        self.dependencies = dependencies
        self.applicationPaths = applicationPaths
        self.bundleIdentifiers = bundleIdentifiers
        self.residualPaths = residualPaths
    }

    package func provides(_ app: AppIdentity) -> Bool {
        guard kind == .cask else { return false }
        if applicationPaths.isEmpty {
            return bundleIdentifiers.contains(app.bundleIdentifier)
        }
        return applicationPaths.contains { $0.caseInsensitiveCompare(app.bundleURL.path) == .orderedSame }
    }
}

package struct BrewInventory: Sendable {
    package let formulae: [BrewPackage]
    package let casks: [BrewPackage]

    package static let empty = BrewInventory(formulae: [], casks: [])

    package init(formulae: [BrewPackage], casks: [BrewPackage]) {
        self.formulae = formulae
        self.casks = casks
    }

    package var outdated: [BrewPackage] {
        (formulae + casks).filter { $0.isOutdated && !$0.isPinned }
    }

    package func cask(providing app: AppIdentity) -> BrewPackage? {
        casks.first { $0.provides(app) }
    }
}

package struct BrewServiceItem: Identifiable, Hashable, Sendable, Decodable {
    package let name: String
    package let status: String?
    package let user: String?

    package var id: String { name }
    package var isRunning: Bool { status == "started" || status == "scheduled" }
}

package struct BrewTap: Identifiable, Hashable, Sendable, Decodable {
    package let name: String
    package let remote: String?
    package let isOfficial: Bool
    package let formulae: [String]
    package let casks: [String]

    package var id: String { name }

    private enum CodingKeys: String, CodingKey {
        case name
        case remote
        case isOfficial = "official"
        case formulae = "formula_names"
        case casks = "cask_tokens"
    }
}
