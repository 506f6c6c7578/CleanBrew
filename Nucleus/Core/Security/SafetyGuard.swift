import Foundation

package enum CleaningScope: String, Sendable {
    case application
    case libraryEntry
    case declaredPath
    case developerCache
    case projectArtifact
    case personalFile
    case font
    case duplicate
    case toolchain
    case aiModel
}

package enum SafetyViolation: DescribedError, Hashable, Sendable {
    case missing
    case malformedPath
    case symbolicLink
    case redirectedPath
    case systemPath
    case appleComponent
    case identifierTooShort
    case protectedEntry
    case outsideAllowedLocations
    case excludedByUser
    case replacedSinceScan
    case notRegenerable

    package var message: LocalizedStringResource {
        switch self {
        case .missing: "L'élément n'existe plus"
        case .malformedPath: "Chemin invalide"
        case .symbolicLink: "Les liens symboliques ne sont jamais supprimés"
        case .redirectedPath: "Le chemin traverse un lien symbolique"
        case .systemPath: "Emplacement système protégé"
        case .appleComponent: "Composant Apple protégé"
        case .identifierTooShort: "Identifiant trop court pour être fiable"
        case .protectedEntry: "Élément partagé ou sensible protégé"
        case .outsideAllowedLocations: "Emplacement hors du périmètre autorisé"
        case .excludedByUser: "Élément exclu dans les réglages"
        case .replacedSinceScan: "L'élément a changé depuis l'analyse"
        case .notRegenerable: "Le projet ne permet plus de recréer ce dossier"
        }
    }
}

package struct ExclusionRule: Codable, Hashable, Sendable, Identifiable {
    package let value: String

    package var id: String { value }

    package init?(_ input: String) {
        let value = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard value.count >= 2 else { return nil }
        self.value = value.hasSuffix("/") ? String(value.dropLast()) : value
    }

    package func matches(path: String, home: String) -> Bool {
        guard value.hasPrefix("/") || value.hasPrefix("~/") else {
            return path.split(separator: "/").contains { matches(entry: LibraryEntryName(String($0))) }
        }
        let expanded = value.hasPrefix("~/") ? home + value.dropFirst() : value
        return path.caseInsensitiveCompare(expanded) == .orderedSame || FileInspector.isPath(path, inside: expanded)
    }

    package func matches(identifier: String) -> Bool {
        matches(entry: LibraryEntryName(identifier))
    }

    private func matches(entry: LibraryEntryName) -> Bool {
        if entry.stem.caseInsensitiveCompare(value) == .orderedSame { return true }
        guard let excluded = ReverseDomainIdentifier(value), let identifier = entry.identifier else { return false }
        return identifier == excluded || identifier.isDescendant(of: excluded)
    }
}

package struct SafetyGuard: Sendable {
    package static let minimumIdentifierLength = 4
    static let personalFileFolders = ["Desktop", "Downloads", "Movies"]
    package static let duplicateFolders = ["Desktop", "Documents", "Downloads", "Movies", "Music", "Pictures"]
    static let fontExtensions: Set<String> = ["ttf", "otf", "ttc", "otc", "dfont"]

    package let layout: FileSystemLayout
    package let exclusions: [ExclusionRule]

    private static let forbiddenRoots = ["/System", "/usr", "/bin", "/sbin"]
    private static let maximumApplicationDepth = 3
    private static let systemEntries: Set<String> = [
        "accounts", "addressbook", "animoji", "apple", "appstore", "askpermissiond", "assistant", "baseband",
        "callhistorydb", "callhistorytransactions", "categories", "cleanbrew", "clouddocs", "cloudkit",
        "com.pollux.cleanbrew", "com.pollux.nucleus", "contextstoreagent", "coresimulator", "crossdevicecopypaste",
        "default.store", "diagnostics_agent", "differentialprivacy", "discrecording.log", "diskimages", "dock", "facetime",
        "familycircle", "familycircled", "fileprovider", "gamekit", "geoservices", "globalpreferences",
        ".globalpreferences", "homeenergyd", "icdd", "icloud", "intelligenceflow", "knowledge",
        "localizationswitcherd", "locationaccessstored", "loginwindow", "mbuseragent", "minilauncher", "mobilesync",
        "music", "networkserviceproxy", "passkit", "photossearch.aapbz", "photosupgrade.aapbz",
        "privacypreservingmeasurement", "sharedfilelistd", "siri", "sirientitycache", "siritts", "sirittsservice",
        "storedownloadd", "syncservices", "systemmigration", "temporaryitems", "tokenbucketratelimiter", "videosubscriptionsd",
    ]
    private static let sharedContainers: Set<String> = ["byhost", "crashreporter", "diagnosticreports", "homebrew"]
    private static let sensitiveLibraryFolders: Set<String> = [
        "accounts", "apple", "autosave information", "calendars", "cloudstorage", "contacts", "coredata",
        "developer", "extensions", "fonts", "keychains", "mail", "messages", "metadata", "mobile documents",
        "mobiledevice", "passes", "photos", "receipts", "reminders", "safari", "security", "sharing", "suggestions",
        "systemextensions", "systemmigration", "updates",
    ]
    private static let personalHomeFolders: Set<String> = ["applications", "library", "movies", "music", "pictures", "public"]
    private static let sensitiveHomeFolders: Set<String> = [".aws", ".gnupg", ".kube", ".password-store", ".ssh", ".trash"]
    private static let sharedHomeFolders: Set<String> = [
        ".cache", ".config", ".docker", ".local", ".local/bin", ".local/share", ".local/state",
    ]

    package init(layout: FileSystemLayout = .system, exclusions: [ExclusionRule] = []) {
        self.layout = layout
        self.exclusions = exclusions
    }

    package static func isProtectedApplication(_ identifier: String) -> Bool {
        systemEntries.contains(identifier.lowercased())
    }

    static func mayHoldProjects(homeFolder name: String) -> Bool {
        !name.hasPrefix(".") && !personalHomeFolders.contains(name.lowercased())
            && ProjectArtifact(rawValue: name) == nil
    }

    var projectFolders: [URL] {
        FileInspector.children(of: layout.home).filter {
            Self.mayHoldProjects(homeFolder: $0.lastPathComponent) && FileInspector.kind(of: $0.path) == .directory
        }
    }

    package func cleanableFile(at url: URL, scope: CleaningScope) throws(SafetyViolation) -> CleanableFile {
        guard let fingerprint = FileInspector.fingerprint(of: url.path) else { throw .missing }
        let file = CleanableFile(url: url, fingerprint: fingerprint, scope: scope)
        try validate(file)
        return file
    }

    package func validate(_ file: CleanableFile) throws(SafetyViolation) {
        let path = file.url.path
        try validateLocation(path, scope: file.scope)
        guard let kind = FileInspector.kind(of: path) else { throw .missing }
        guard kind != .symbolicLink else { throw .symbolicLink }
        guard FileInspector.canonicalPath(path)?.caseInsensitiveCompare(path) == .orderedSame else {
            throw .redirectedPath
        }
        guard FileInspector.fingerprint(of: path) == file.fingerprint else { throw .replacedSinceScan }

        switch file.scope {
        case .application:
            try validateApplication(at: file.url)
        case .projectArtifact:
            guard kind == .directory,
                  ProjectArtifact(rawValue: file.url.lastPathComponent)?
                      .isRegenerable(in: file.url.deletingLastPathComponent()) == true
            else { throw .notRegenerable }
        case .personalFile, .font:
            guard kind == .regularFile, !isInsidePackage(file.url) else { throw .protectedEntry }
        case .duplicate:
            guard kind == .regularFile, !isInsidePackage(file.url),
                  !GitRepository.contains(file.url.deletingLastPathComponent(), home: layout.home)
            else { throw .protectedEntry }
        case .toolchain, .aiModel:
            guard kind == .directory else { throw .protectedEntry }
        case .libraryEntry, .declaredPath, .developerCache:
            if isTopLevelHomeEntry(path), kind != .directory { throw .protectedEntry }
        }
    }

    package func validateLocation(_ path: String, scope: CleaningScope) throws(SafetyViolation) {
        let components = path.split(separator: "/", omittingEmptySubsequences: false).dropFirst().map(String.init)
        guard path.hasPrefix("/"), !path.contains("\0"),
              components.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." })
        else { throw .malformedPath }

        let forbidden = Self.forbiddenRoots + Self.forbiddenRoots.map { layout.root.path + $0 }
        guard !forbidden.contains(where: { isSameOrInside(path, $0) }) else { throw .systemPath }
        guard !components.contains(where: { LibraryEntryName($0).isApple || $0.lowercased().contains("com.apple.") }) else {
            throw .appleComponent
        }

        switch scope {
        case .application: try validateApplicationLocation(path)
        case .libraryEntry: try validateLibraryEntry(path)
        case .declaredPath: try validateDeclaredPath(path)
        case .developerCache: try validateDeveloperCache(path)
        case .projectArtifact: try validateProjectArtifact(path)
        case .personalFile: try validatePersonalFile(path, folders: Self.personalFileFolders)
        case .duplicate: try validatePersonalFile(path, folders: Self.duplicateFolders)
        case .font: try validateFont(path)
        case .toolchain: try validateToolchain(path)
        case .aiModel: try validateAIModel(path)
        }
        guard !exclusions.contains(where: { $0.matches(path: path, home: layout.home.path) }) else {
            throw .excludedByUser
        }
    }

    package func validateIdentifier(_ identifier: String) throws(SafetyViolation) {
        guard identifier.count >= Self.minimumIdentifierLength else { throw .identifierTooShort }
        guard !LibraryEntryName(identifier).isApple else { throw .appleComponent }
        guard !exclusions.contains(where: { $0.matches(identifier: identifier) }) else { throw .excludedByUser }
    }

    private func validateApplication(at url: URL) throws(SafetyViolation) {
        guard let identifier = BundleReader.bundleIdentifier(at: url) else { throw .protectedEntry }
        try validateIdentifier(identifier)
        guard !Self.isProtectedApplication(identifier) else { throw .protectedEntry }
    }

    private func validateApplicationLocation(_ path: String) throws(SafetyViolation) {
        for directory in layout.applicationDirectories {
            guard let relative = relativeComponents(of: path, in: directory) else { continue }
            guard relative.count <= Self.maximumApplicationDepth,
                  relative.last?.lowercased().hasSuffix(".app") == true,
                  !relative.dropLast().contains(where: { $0.lowercased().hasSuffix(".app") })
            else { throw .outsideAllowedLocations }
            return
        }
        throw .outsideAllowedLocations
    }

    private func validateLibraryEntry(_ path: String) throws(SafetyViolation) {
        let url = URL(filePath: path)
        let parent = url.deletingLastPathComponent().path
        guard layout.scanDirectories.contains(where: { $0.url.path.caseInsensitiveCompare(parent) == .orderedSame })
        else { throw .outsideAllowedLocations }
        try validateNames([url.lastPathComponent])
    }

    private func validateDeclaredPath(_ path: String) throws(SafetyViolation) {
        for library in [layout.userLibrary, layout.sharedLibrary] {
            guard let relative = relativeComponents(of: path, in: library) else { continue }
            guard relative.count >= 2 else { throw .protectedEntry }
            guard !Self.sensitiveLibraryFolders.contains(relative[0].lowercased()) else { throw .protectedEntry }
            try validateNames(Array(relative.dropFirst()))
            return
        }
        if let relative = relativeComponents(of: path, in: layout.root.appending(path: "Users/Shared")) {
            try validateNames(relative)
            return
        }
        guard let relative = relativeComponents(of: path, in: layout.home), relative[0].hasPrefix(".") else {
            throw .outsideAllowedLocations
        }
        guard !Self.sensitiveHomeFolders.contains(relative[0].lowercased()),
              !Self.sharedHomeFolders.contains(relative.joined(separator: "/").lowercased())
        else { throw .protectedEntry }
        try validateNames(relative)
    }

    private func validateDeveloperCache(_ path: String) throws(SafetyViolation) {
        guard DeveloperCache.allCases.contains(where: { layout.url(of: $0).path == path }) else { throw .outsideAllowedLocations }
    }

    private func validateProjectArtifact(_ path: String) throws(SafetyViolation) {
        guard let relative = relativeComponents(of: path, in: layout.home), relative.count >= 2,
              Self.mayHoldProjects(homeFolder: relative[0]),
              ProjectArtifact(rawValue: relative[relative.count - 1]) != nil,
              relative.dropLast().allSatisfy({ !$0.hasPrefix(".") && ProjectArtifact(rawValue: $0) == nil })
        else { throw .outsideAllowedLocations }
    }

    private func validateToolchain(_ path: String) throws(SafetyViolation) {
        let url = URL(filePath: path)
        guard Toolchain.isVersion(url.lastPathComponent),
              Toolchain.allCases.contains(where: { layout.url(of: $0).path == url.deletingLastPathComponent().path })
        else { throw .outsideAllowedLocations }
    }

    private func validateAIModel(_ path: String) throws(SafetyViolation) {
        guard AIModelLibrary.allCases.contains(where: { library in
            relativeComponents(of: path, in: layout.url(of: library)).map(library.holdsModel) ?? false
        }) else { throw .outsideAllowedLocations }
    }

    private func validatePersonalFile(_ path: String, folders: [String]) throws(SafetyViolation) {
        guard let relative = relativeComponents(of: path, in: layout.home), relative.count >= 2,
              folders.contains(relative[0]), !relative.contains(where: { $0.hasPrefix(".") })
        else { throw .outsideAllowedLocations }
    }

    private func validateFont(_ path: String) throws(SafetyViolation) {
        guard let relative = layout.fontDirectories.lazy.compactMap({ relativeComponents(of: path, in: $0) }).first,
              !relative.contains(where: { $0.hasPrefix(".") }),
              Self.fontExtensions.contains(URL(filePath: path).pathExtension.lowercased())
        else { throw .outsideAllowedLocations }
    }

    private func isInsidePackage(_ url: URL) -> Bool {
        sequence(first: url.deletingLastPathComponent()) { $0.deletingLastPathComponent() }
            .prefix { $0.path.count > layout.home.path.count || FileInspector.isPath($0.path, inside: layout.sharedLibrary.path) }
            .contains { (try? $0.resourceValues(forKeys: [.isPackageKey]))?.isPackage == true }
    }

    private func validateNames(_ components: [String]) throws(SafetyViolation) {
        let stems = components.map { LibraryEntryName($0).stem.lowercased() }
        guard let last = stems.last, last.count >= Self.minimumIdentifierLength else { throw .identifierTooShort }
        guard !Self.sharedContainers.contains(last),
              !zip(stems, components).contains(where: {
                  Self.systemEntries.contains($0) || Self.systemEntries.contains($1.lowercased())
              })
        else { throw .protectedEntry }
    }

    private func isTopLevelHomeEntry(_ path: String) -> Bool {
        relativeComponents(of: path, in: layout.home)?.count == 1
    }

    private func relativeComponents(of path: String, in directory: URL) -> [String]? {
        guard FileInspector.isPath(path, inside: directory.path) else { return nil }
        let count = directory.path.split(separator: "/").count
        return path.split(separator: "/").dropFirst(count).map(String.init)
    }

    private func isSameOrInside(_ path: String, _ directory: String) -> Bool {
        path.caseInsensitiveCompare(directory) == .orderedSame || FileInspector.isPath(path, inside: directory)
    }
}
