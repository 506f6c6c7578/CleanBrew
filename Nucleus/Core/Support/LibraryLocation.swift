import Foundation

package enum LibraryLocation: String, CaseIterable, Sendable {
    case applicationSupport = "Application Support"
    case caches = "Caches"
    case preferences = "Preferences"
    case hostPreferences = "Preferences/ByHost"
    case logs = "Logs"
    case containers = "Containers"
    case groupContainers = "Group Containers"
    case applicationScripts = "Application Scripts"
    case savedState = "Saved Application State"
    case webKit = "WebKit"
    case httpStorages = "HTTPStorages"
    case cookies = "Cookies"
    case launchAgents = "LaunchAgents"
    case launchDaemons = "LaunchDaemons"
    case privilegedHelpers = "PrivilegedHelperTools"

    package static let userLocations: [Self] = allCases.filter { $0 != .launchDaemons && $0 != .privilegedHelpers }
    package static let sharedLocations: [Self] = [
        .applicationSupport, .caches, .preferences, .logs, .launchAgents, .launchDaemons, .privilegedHelpers,
    ]
    package static let orphanLocations: [Self] = [
        .applicationSupport, .caches, .containers, .preferences, .logs, .savedState, .webKit, .httpStorages,
    ]

    package var matchesNames: Bool {
        [.applicationSupport, .caches, .logs].contains(self)
    }

    package var holdsLaunchItems: Bool {
        self == .launchAgents || self == .launchDaemons
    }

    package var requiresFullDiskAccess: Bool {
        [.containers, .groupContainers].contains(self)
    }
}

package struct ScanDirectory: Hashable, Sendable {
    package let location: LibraryLocation
    package let url: URL
    package let isShared: Bool

    package var displayName: String {
        (isShared ? "/Library/" : "~/Library/") + location.rawValue
    }
}

package struct FileSystemLayout: Sendable {
    package let root: URL
    package let home: URL

    package static let system = FileSystemLayout(
        root: URL(filePath: "/", directoryHint: .isDirectory),
        home: FileManager.default.homeDirectoryForCurrentUser
    )

    package init(root: URL, home: URL) {
        self.root = Self.canonical(root)
        self.home = Self.canonical(home)
    }

    package var userLibrary: URL { home.appending(path: "Library") }
    package var trash: URL { home.appending(path: ".Trash") }
    package var dataFolder: URL { userLibrary.appending(path: "Application Support/CleanBrew") }
    package var hostsFile: URL { root.appending(path: "private/etc/hosts") }
    package var sharedLibrary: URL { root.appending(path: "Library") }
    package var applicationDirectories: [URL] {
        [root.appending(path: "Applications"), home.appending(path: "Applications")]
    }

    package var fontDirectories: [URL] {
        [userLibrary.appending(path: "Fonts"), sharedLibrary.appending(path: "Fonts")]
    }

    package var scanDirectories: [ScanDirectory] {
        LibraryLocation.userLocations.map { directory(for: $0, isShared: false) }
            + LibraryLocation.sharedLocations.map { directory(for: $0, isShared: true) }
    }

    package func directory(for location: LibraryLocation, isShared: Bool) -> ScanDirectory {
        let library = isShared ? sharedLibrary : userLibrary
        return ScanDirectory(location: location, url: library.appending(path: location.rawValue), isShared: isShared)
    }

    package func url(of cache: DeveloperCache) -> URL {
        home.appending(path: cache.rawValue)
    }

    package func url(of toolchain: Toolchain) -> URL {
        home.appending(path: toolchain.versionsPath)
    }

    package func url(of library: AIModelLibrary) -> URL {
        home.appending(path: library.path)
    }

    package func resolve(declaredPath: String) -> String? {
        if declaredPath.hasPrefix("~/") {
            return home.path + declaredPath.dropFirst()
        }
        guard declaredPath.hasPrefix("/") else { return nil }
        return root.path == "/" ? declaredPath : root.path + declaredPath
    }

    private static func canonical(_ url: URL) -> URL {
        URL(filePath: FileInspector.canonicalPath(url.path) ?? url.path, directoryHint: .isDirectory)
    }
}
