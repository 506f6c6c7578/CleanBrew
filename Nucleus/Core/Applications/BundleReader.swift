import CoreServices
import Foundation
import Security

package enum BundleReader {
    private static let embeddedDirectories = [
        "PlugIns", "XPCServices", "Extensions", "Frameworks", "Helpers", "Library/LoginItems",
        "Library/SystemExtensions", "Library/QuickLook", "Library/Spotlight",
    ]
    private static let bundleExtensions: Set<String> = [
        "app", "appex", "xpc", "systemextension", "qlgenerator", "mdimporter",
    ]

    package static func identity(at url: URL) -> AppIdentity? {
        guard let info = infoDictionary(at: url),
              let identifier = info["CFBundleIdentifier"] as? String, !identifier.isEmpty
        else { return nil }

        let fileName = url.deletingPathExtension().lastPathComponent
        let declaredNames = ["CFBundleDisplayName", "CFBundleName"].compactMap { info[$0] as? String }
        let signature = signature(at: url)
        let contents = url.appending(path: "Contents")
        return AppIdentity(
            bundleIdentifier: identifier,
            displayName: fileName,
            names: Set(declaredNames + [fileName]).filter { !$0.isEmpty },
            bundleURL: url,
            embeddedIdentifiers: embeddedIdentifiers(in: contents),
            privilegedIdentifiers: privilegedIdentifiers(in: contents, info: info),
            applicationGroups: signature.groups,
            teamIdentifier: signature.team
        )
    }

    package static func application(at url: URL) -> InstalledApp? {
        guard let identity = identity(at: url), let info = infoDictionary(at: url) else { return nil }
        let version = (info["CFBundleShortVersionString"] ?? info["CFBundleVersion"]) as? String
        return InstalledApp(
            identity: identity,
            version: version,
            isFromAppStore: FileInspector.exists(url.appending(path: "Contents/_MASReceipt/receipt").path),
            lastUsed: lastUsedDate(of: url)
        )
    }

    package static func bundleIdentifier(at url: URL) -> String? {
        infoDictionary(at: url)?["CFBundleIdentifier"] as? String
    }

    static func executable(at url: URL) -> URL? {
        guard let name = infoDictionary(at: url)?["CFBundleExecutable"] as? String, !name.isEmpty, !name.contains("/") else { return nil }
        return ["Contents/MacOS", "WrappedBundle", "Versions/Current", ""].lazy
            .map { url.appending(path: $0).appending(path: name) }
            .first { FileManager.default.fileExists(atPath: $0.path) }
    }

    package static func propertyList(at url: URL) -> [String: Any]? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
    }

    private static func infoDictionary(at url: URL) -> [String: Any]? {
        ["Contents/Info.plist", "WrappedBundle/Info.plist", "Resources/Info.plist"].lazy
            .compactMap { propertyList(at: url.appending(path: $0)) }
            .first
    }

    private static func embeddedIdentifiers(in contents: URL) -> Set<String> {
        let bundles = embeddedDirectories
            .flatMap { FileInspector.children(of: contents.appending(path: $0)) }
            .filter { bundleExtensions.contains($0.pathExtension.lowercased()) }
        return Set(bundles.compactMap(bundleIdentifier))
    }

    private static func privilegedIdentifiers(in contents: URL, info: [String: Any]) -> Set<String> {
        let declared = (info["SMPrivilegedExecutables"] as? [String: Any])?.keys.map { $0 } ?? []
        let helpers = FileInspector.children(of: contents.appending(path: "Library/LaunchServices"))
            .map(\.lastPathComponent)
        let labels = ["Library/LaunchAgents", "Library/LaunchDaemons"]
            .flatMap { FileInspector.children(of: contents.appending(path: $0)) }
            .compactMap { propertyList(at: $0)?["Label"] as? String }
        return Set(declared + helpers + labels).filter { ReverseDomainIdentifier($0) != nil }
    }

    private static func signature(at url: URL) -> (team: String?, groups: Set<String>) {
        guard let code = SignatureInspector.staticCode(at: url) else { return (nil, []) }
        let values = SignatureInspector.signingInformation(of: code)
        let entitlements = values[kSecCodeInfoEntitlementsDict as String] as? [String: Any]
        let groups = entitlements?["com.apple.security.application-groups"] as? [String] ?? []
        return (values[kSecCodeInfoTeamIdentifier as String] as? String, Set(groups))
    }

    private static func lastUsedDate(of url: URL) -> Date? {
        guard let item = MDItemCreateWithURL(nil, url as CFURL) else { return nil }
        return MDItemCopyAttribute(item, kMDItemLastUsedDate) as? Date
    }
}
