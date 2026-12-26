import Foundation

struct LibraryEntry: Sendable {
    let url: URL
    let name: LibraryEntryName
    let directory: ScanDirectory
    let launch: LaunchDefinition?
}

struct LibraryReader: Sendable {
    let layout: FileSystemLayout
    let hasFullDiskAccess: Bool

    func entries(in directory: ScanDirectory) -> [LibraryEntry] {
        FileInspector.children(of: directory.url).compactMap { url in
            entry(at: url, in: directory)
        }
    }

    func entry(at url: URL) -> LibraryEntry? {
        directory(containing: url).flatMap { entry(at: url, in: $0) }
    }

    private func directory(containing url: URL) -> ScanDirectory? {
        let parent = url.deletingLastPathComponent().path
        return layout.scanDirectories.first { $0.url.path.caseInsensitiveCompare(parent) == .orderedSame }
    }

    func size(of url: URL) -> Int64? {
        let isProtected = LibraryLocation.allCases.contains { location in
            location.requiresFullDiskAccess
                && FileInspector.isPath(url.path, inside: layout.directory(for: location, isShared: false).url.path)
        }
        return isProtected && !hasFullDiskAccess ? nil : FileInspector.size(of: url)
    }

    func expand(declaredPath: String) -> [URL] {
        guard let pattern = layout.resolve(declaredPath: declaredPath) else { return [] }
        var matches = glob_t()
        defer { globfree(&matches) }
        guard glob(pattern, GLOB_BRACE | GLOB_NOSORT, nil, &matches) == 0, let paths = matches.gl_pathv else { return [] }
        return (0 ..< Int(matches.gl_matchc))
            .compactMap { paths[$0].map { String(cString: $0) } }
            .map { path in
                let isLink = FileInspector.kind(of: path) == .symbolicLink
                return URL(filePath: isLink ? path : FileInspector.canonicalPath(path) ?? path)
            }
    }

    private func entry(at url: URL, in directory: ScanDirectory) -> LibraryEntry? {
        entryName(for: url, in: directory).map { name in
            LibraryEntry(
                url: url,
                name: name,
                directory: directory,
                launch: directory.location.holdsLaunchItems ? LaunchDefinition(url: url) : nil
            )
        }
    }

    private func entryName(for url: URL, in directory: ScanDirectory) -> LibraryEntryName? {
        guard directory.location == .containers, UUID(uuidString: url.lastPathComponent) != nil else {
            return LibraryEntryName(url.lastPathComponent)
        }
        guard hasFullDiskAccess else { return nil }
        let metadata = BundleReader.propertyList(at: url.appending(path: ".com.apple.containermanagerd.metadata.plist"))
        return (metadata?["MCMMetadataIdentifier"] as? String).map(LibraryEntryName.init)
    }
}
