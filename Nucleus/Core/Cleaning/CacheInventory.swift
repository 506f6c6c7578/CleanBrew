import Foundation

package struct CacheItem: Identifiable, Hashable, Sendable {
    package let file: CleanableFile
    package let users: [AppIdentity]
    package let size: Int64

    package var id: String { file.url.path }

    package func refusal(runtime: any ApplicationRuntime) -> CleaningOutcome? {
        users.first(where: runtime.isRunning).map { app in
            CleaningOutcome(url: file.url, result: .refused(String(localized: "\(app.displayName) est ouverte")))
        }
    }
}

package struct CacheInventory: Sendable {
    private let safety: SafetyGuard

    package init(safety: SafetyGuard) {
        self.safety = safety
    }

    package func scan(brew: BrewInventory, index: OwnershipIndex, progress: WorkProgress? = nil) async -> [CacheItem] {
        let directory = safety.layout.directory(for: .caches, isShared: false)
        let declarations = declaredPaths(brew: brew, index: index)
        return await FileInspector.children(of: directory.url).concurrentCompactMap(progress: progress) { url in
            guard let file = try? safety.cleanableFile(at: url, scope: .libraryEntry),
                  let size = FileInspector.size(of: url), size > 0
            else { return nil }
            let claimants = index.claims(for: LibraryEntryName(url.lastPathComponent), in: directory)
                .sorted { $0.evidence.confidence > $1.evidence.confidence }
                .map(\.app)
            let declarants = declarations.filter { FileInspector.isPath($0.path, inside: url.path) }.map(\.app)
            let users = (claimants + declarants).reduce(into: [AppIdentity]()) { users, app in
                if !users.contains(app) { users.append(app) }
            }
            return CacheItem(file: file, users: users, size: size)
        }
        .sorted { $0.size > $1.size }
    }

    private func declaredPaths(brew: BrewInventory, index: OwnershipIndex) -> [(path: String, app: AppIdentity)] {
        index.profiles.map(\.app).flatMap { app in
            (brew.cask(providing: app)?.residualPaths ?? []).compactMap { declaredPath in
                safety.layout.resolve(declaredPath: declaredPath).map { ($0, app) }
            }
        }
    }
}
