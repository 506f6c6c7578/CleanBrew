import Foundation

package struct AppCatalog: Sendable {
    package let applications: [InstalledApp]
    package let index: OwnershipIndex

    package static let empty = AppCatalog(applications: [], index: OwnershipIndex(applications: []))
}

package actor AppDiscoveryService {
    private let layout: FileSystemLayout
    private static let maximumDepth = 3
    private static let systemApplications = ["System/Applications", "System/Library/CoreServices"]
    private static let componentDirectories = [
        "Extensions", "PreferencePanes", "Input Methods", "QuickLook", "Screen Savers", "Internet Plug-Ins",
        "Audio/Plug-Ins/HAL", "Audio/Plug-Ins/Components", "Audio/Plug-Ins/VST", "Audio/Plug-Ins/VST3",
        "Frameworks", "SystemExtensions", "Application Support",
    ]
    private static let bundleExtensions: Set<String> = [
        "app", "kext", "prefpane", "qlgenerator", "saver", "plugin", "driver", "component", "vst", "vst3",
        "framework", "systemextension",
    ]

    package init(layout: FileSystemLayout = .system) {
        self.layout = layout
    }

    package func catalog(brew: BrewInventory) async -> AppCatalog {
        async let applications = applications(brew: brew)
        async let components = componentIdentities()
        let discovered = await applications
        let identities = await discovered.map(\.identity) + components
        return AppCatalog(
            applications: discovered.filter { app in
                let identifier = app.identity.bundleIdentifier
                return !LibraryEntryName(identifier).isApple && !SafetyGuard.isProtectedApplication(identifier)
            },
            index: OwnershipIndex(applications: identities)
        )
    }

    private func applications(brew: BrewInventory) async -> [InstalledApp] {
        let urls = layout.applicationDirectories.flatMap { Self.applicationURLs(in: $0, depth: 1) }
        return await urls.concurrentCompactMap { url in
            guard var app = BundleReader.application(at: url) else { return nil }
            if let cask = brew.cask(providing: app.identity) {
                app.source = .homebrew(token: cask.token)
            }
            return app
        }
    }

    private func componentIdentities() async -> [AppIdentity] {
        let system = Self.systemApplications.flatMap {
            Self.applicationURLs(in: layout.root.appending(path: $0), depth: Self.maximumDepth - 1)
        }
        return await (system + Self.componentURLs(in: layout)).concurrentCompactMap(BundleReader.identity)
    }

    static func componentURLs(in layout: FileSystemLayout) -> [URL] {
        [layout.userLibrary, layout.sharedLibrary]
            .flatMap { library in componentDirectories.map { library.appending(path: $0) } }
            .flatMap(FileInspector.children)
            .filter { bundleExtensions.contains($0.pathExtension.lowercased()) }
    }

    private static func applicationURLs(in directory: URL, depth: Int) -> [URL] {
        FileInspector.children(of: directory).flatMap { url -> [URL] in
            guard FileInspector.kind(of: url.path) == .directory else { return [] }
            if url.pathExtension.lowercased() == "app" { return [url] }
            return depth < maximumDepth ? applicationURLs(in: url, depth: depth + 1) : []
        }
    }
}
