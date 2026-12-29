import Foundation

package struct AppExtension: Identifiable, Hashable, Sendable {
    package enum Kind: String, Sendable {
        case finder = "com.apple.FinderSync"
        case quickLookPreview = "com.apple.quicklook.preview"
        case quickLookThumbnail = "com.apple.quicklook.thumbnail"
        case share = "com.apple.share-services"
        case safari = "com.apple.Safari.extension"
        case safariWeb = "com.apple.Safari.web-extension"
        case safariBlocker = "com.apple.Safari.content-blocker"
        case widget = "com.apple.widgetkit-extension"
        case passwords = "com.apple.authentication-services-credential-provider-ui"
        case vpn = "com.apple.networkextension.packet-tunnel"
        case files = "com.apple.fileprovider-nonui"
        case screenSaver = "com.apple.screensaver"

        package var label: LocalizedStringResource {
            switch self {
            case .finder: "Finder"
            case .quickLookPreview, .quickLookThumbnail: "Coup d'œil"
            case .share: "Partage"
            case .safari, .safariWeb, .safariBlocker: "Safari"
            case .widget: "Widget"
            case .passwords: "Mots de passe"
            case .vpn: "VPN"
            case .files: "Fichiers"
            case .screenSaver: "Économiseur d'écran"
            }
        }

        package var isManagedBySafari: Bool { [.safari, .safariWeb, .safariBlocker].contains(self) }

        package var isSwitchable: Bool {
            [.finder, .quickLookPreview, .quickLookThumbnail, .share].contains(self)
        }
    }

    package let identifier: String
    package let name: String
    package let kind: Kind
    package let url: URL
    package let ownerName: String?
    package let isEnabled: Bool

    package var id: String { url.path }
}

package struct PluginBundle: Identifiable, Hashable, Sendable {
    package let file: CleanableFile
    package let folderName: String

    package var id: String { file.url.path }
}

package enum ExtensionError: DescribedError, Sendable {
    case notSwitchable
    case commandFailed

    package var message: LocalizedStringResource {
        switch self {
        case .notSwitchable: "Cette extension se gère dans les Réglages Système"
        case .commandFailed: "macOS a refusé la modification"
        }
    }
}

package struct ExtensionService: Sendable {
    private static let pluginkit = URL(filePath: "/usr/bin/pluginkit")
    private static let pluginFolders = [
        "QuickLook", "Screen Savers", "PreferencePanes", "Input Methods", "Internet Plug-Ins", "Spotlight",
    ]

    private let runner: any CommandRunning

    package init(runner: any CommandRunning = ProcessRunner()) {
        self.runner = runner
    }

    package func extensions() async -> [AppExtension] {
        guard let result = try? await runner.run(Command(executable: Self.pluginkit, arguments: ["-mAvvv"], timeout: .seconds(30))) else { return [] }
        return Self.parse(result.outputText)
    }

    package func plugins(safety: SafetyGuard) async -> [PluginBundle] {
        [safety.layout.userLibrary, safety.layout.sharedLibrary].flatMap { library in
            Self.pluginFolders.flatMap { folder in
                FileInspector.children(of: library.appending(path: folder)).compactMap { url in
                    guard BundleReader.bundleIdentifier(at: url) != nil,
                          let file = try? safety.cleanableFile(at: url, scope: .declaredPath)
                    else { return nil }
                    return PluginBundle(file: file, folderName: folder)
                }
            }
        }
    }

    package func setEnabled(_ isEnabled: Bool, for item: AppExtension) async throws {
        guard item.kind.isSwitchable, Self.isValid(item.identifier) else { throw ExtensionError.notSwitchable }
        let arguments = ["-e", isEnabled ? "use" : "ignore", "-i", item.identifier]
        guard try await runner.run(Command(executable: Self.pluginkit, arguments: arguments)).status == 0 else {
            throw ExtensionError.commandFailed
        }
    }

    static func parse(_ output: String) -> [AppExtension] {
        output.split(separator: "\n\n").compactMap { block in
            let lines = block.split(separator: "\n")
            guard let header = lines.first?.wholeMatch(of: #/\s*([+\-!=?])?\s*([^\s(]+)\(.*\)/#) else { return nil }
            let fields = lines.dropFirst().reduce(into: [String: String]()) { fields, line in
                guard let separator = line.range(of: " = ") else { return }
                fields[line[..<separator.lowerBound].trimmingCharacters(in: .whitespaces)] = String(line[separator.upperBound...])
            }
            let identifier = String(header.2)
            guard let path = fields["Path"], let kind = fields["SDK"].flatMap(AppExtension.Kind.init),
                  isValid(identifier), !LibraryEntryName(identifier).isApple
            else { return nil }
            return AppExtension(
                identifier: identifier,
                name: fields["Display Name"] ?? identifier,
                kind: kind,
                url: URL(filePath: path),
                ownerName: fields["Parent Name"],
                isEnabled: header.1.map { $0 == "+" } ?? (kind != .finder)
            )
        }
        .sorted { ($0.ownerName ?? $0.name).localizedCaseInsensitiveCompare($1.ownerName ?? $1.name) == .orderedAscending }
    }

    private static func isValid(_ identifier: String) -> Bool {
        identifier.wholeMatch(of: #/[A-Za-z0-9][A-Za-z0-9._\-]*/#) != nil
    }
}
