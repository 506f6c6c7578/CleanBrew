import Foundation

enum BrewInventoryParser {
    static func parse(_ data: Data) throws(HomebrewError) -> BrewInventory {
        guard let payload = try? decoder.decode(Payload.self, from: data) else { throw .unreadableOutput }
        return BrewInventory(formulae: payload.formulae.compactMap(\.package), casks: payload.casks.compactMap(\.package))
    }

    private static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return decoder
    }()

    private struct Payload: Decodable {
        let formulae: [Formula]
        let casks: [Cask]
    }

    private struct Formula: Decodable {
        struct Versions: Decodable { let stable: String? }
        struct Installation: Decodable {
            struct Dependency: Decodable { let fullName: String }

            let version: String
            let installedOnRequest: Bool?
            let runtimeDependencies: [Dependency]?
        }

        let name: String
        let fullName: String
        let desc: String?
        let homepage: String?
        let versions: Versions
        let revision: Int?
        let installed: [Installation]
        let dependencies: [String]?
        let outdated: Bool?
        let pinned: Bool?
        let deprecated: Bool?
        let disabled: Bool?

        var package: BrewPackage? {
            guard let current = installed.last else { return nil }
            let suffix = revision.flatMap { $0 > 0 ? "_\($0)" : nil } ?? ""
            return BrewPackage(
                kind: .formula,
                token: fullName,
                name: name,
                summary: desc,
                homepage: homepage.flatMap(webURL),
                installedVersion: current.version,
                latestVersion: versions.stable.map { $0 + suffix } ?? current.version,
                isOutdated: outdated ?? false,
                isPinned: pinned ?? false,
                isDeprecated: (deprecated ?? false) || (disabled ?? false),
                isInstalledOnRequest: current.installedOnRequest ?? true,
                dependencies: current.runtimeDependencies?.map(\.fullName) ?? dependencies ?? []
            )
        }
    }

    private struct Cask: Decodable {
        let token: String
        let fullToken: String?
        let name: [String]
        let desc: String?
        let homepage: String?
        let version: String
        let installed: String?
        let outdated: Bool?
        let pinned: Bool?
        let deprecated: Bool?
        let disabled: Bool?
        let artifacts: [JSONValue]?

        var package: BrewPackage? {
            guard let installed else { return nil }
            let artifacts = CaskArtifacts(artifacts ?? [])
            return BrewPackage(
                kind: .cask,
                token: fullToken ?? token,
                name: name.first ?? token,
                summary: desc,
                homepage: homepage.flatMap(webURL),
                installedVersion: installed,
                latestVersion: version,
                isOutdated: outdated ?? false,
                isPinned: pinned ?? false,
                isDeprecated: (deprecated ?? false) || (disabled ?? false),
                applicationPaths: artifacts.applicationPaths,
                bundleIdentifiers: artifacts.bundleIdentifiers,
                residualPaths: artifacts.residualPaths
            )
        }
    }

    private static func webURL(_ value: String) -> URL? {
        guard let url = URL(string: value), url.scheme == "https" || url.scheme == "http" else { return nil }
        return url
    }
}

private struct CaskArtifacts {
    let applicationPaths: [String]
    let bundleIdentifiers: Set<String>
    let residualPaths: [String]

    init(_ artifacts: [JSONValue]) {
        applicationPaths = artifacts.compactMap(Self.applicationPath)
        let stanzas = ["uninstall", "zap"].flatMap { key in
            artifacts.compactMap { $0[key] }.flatMap(\.elements)
        }
        bundleIdentifiers = Set(stanzas.flatMap { $0["quit"]?.strings ?? [] })
        residualPaths = stanzas.flatMap { stanza in
            ["trash", "delete"].flatMap { stanza[$0]?.strings ?? [] }
        }
    }

    private static func applicationPath(_ artifact: JSONValue) -> String? {
        guard let values = artifact["app"]?.elements else { return nil }
        let target = artifact["target"]?.string ?? values.compactMap { $0["target"]?.string }.first
        guard let path = target ?? values.first?.string else { return nil }
        return path.hasPrefix("/") ? path : "/Applications/" + (path as NSString).lastPathComponent
    }
}
