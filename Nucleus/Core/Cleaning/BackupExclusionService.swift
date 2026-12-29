import Foundation

package struct BackupFolder: Identifiable, Hashable, Sendable {
    package enum Content: Hashable, Sendable {
        case cache(DeveloperCache)
        case project(ProjectArtifact)
    }

    package enum Status: Hashable, Sendable {
        case included
        case excluded
        case excludedByMacOS
    }

    package let file: CleanableFile
    package let content: Content
    package let size: Int64
    package var status: Status

    package var id: String { file.url.path }

    package var name: String {
        switch content {
        case let .cache(cache): String(localized: cache.title)
        case .project: file.url.deletingLastPathComponent().lastPathComponent
        }
    }
}

package enum BackupExclusionError: DescribedError, Sendable {
    case unavailable
    case managedByMacOS
    case notChanged

    package var message: LocalizedStringResource {
        switch self {
        case .unavailable: "Time Machine n'a pas indiqué les dossiers exclus"
        case .managedByMacOS: "Ce dossier est déjà exclu par macOS ou par vos réglages Time Machine"
        case .notChanged: "macOS n'a pas enregistré le changement"
        }
    }
}

package struct BackupExclusionService: Sendable {
    private static let tmutil = URL(filePath: "/usr/bin/tmutil")
    private static let batchSize = 200
    private static let maximumAttempts = 4
    private static let settlingDelay = Duration.milliseconds(50)

    private let runner: any CommandRunning

    package init(runner: any CommandRunning = ProcessRunner()) {
        self.runner = runner
    }

    package func folders(safety: SafetyGuard, progress: WorkProgress? = nil) async throws -> [BackupFolder] {
        let caches = await DeveloperCacheInventory(safety: safety).scan()
        let projects = await ProjectArtifactInventory(safety: safety, runner: runner).scan(progress: progress)
        let candidates = caches.map { ($0.file, BackupFolder.Content.cache($0.cache), $0.size) }
            + projects.map { ($0.file, BackupFolder.Content.project($0.artifact), $0.size) }
        let excluded = try await excludedPaths(among: candidates.map(\.0.url.path))
        return candidates.map { file, content, size in
            BackupFolder(file: file, content: content, size: size, status: Self.status(of: file.url, isExcluded: excluded.contains(file.url.path)))
        }
        .sorted { $0.size > $1.size }
    }

    package func setExcluded(_ isExcluded: Bool, _ folder: BackupFolder, safety: SafetyGuard) async throws {
        guard folder.status != .excludedByMacOS else { throw BackupExclusionError.managedByMacOS }
        try safety.validate(folder.file)
        var url = folder.file.url
        var values = URLResourceValues()
        values.isExcludedFromBackup = isExcluded
        for _ in 0 ..< Self.maximumAttempts {
            try url.setResourceValues(values)
            try await Task.sleep(for: Self.settlingDelay)
            if Self.isMarked(url) == isExcluded { return }
        }
        throw BackupExclusionError.notChanged
    }

    static func parse(_ data: Data) -> Set<String>? {
        guard let entries = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [[String: Any]] else { return nil }
        return Set(entries.compactMap { entry in
            guard let path = entry["Path"] as? String, (entry["IsExcluded"] as? NSNumber)?.boolValue == true else { return nil }
            return path
        })
    }

    private static func status(of url: URL, isExcluded: Bool) -> BackupFolder.Status {
        if isMarked(url) { return .excluded }
        return isExcluded ? .excludedByMacOS : .included
    }

    private static func isMarked(_ url: URL) -> Bool {
        var url = url
        url.removeAllCachedResourceValues()
        return (try? url.resourceValues(forKeys: [.isExcludedFromBackupKey]))?.isExcludedFromBackup == true
    }

    private func excludedPaths(among paths: [String]) async throws -> Set<String> {
        var excluded: Set<String> = []
        for start in stride(from: 0, to: paths.count, by: Self.batchSize) {
            let batch = paths[start ..< min(start + Self.batchSize, paths.count)]
            let result = try await runner.run(Command(executable: Self.tmutil, arguments: ["isexcluded", "-X"] + batch, timeout: .seconds(60)))
            guard result.status == 0, let found = Self.parse(result.output) else { throw BackupExclusionError.unavailable }
            excluded.formUnion(found)
        }
        return excluded
    }
}
