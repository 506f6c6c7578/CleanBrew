import Foundation

package struct DeveloperCacheInventory: Sendable {
    private let safety: SafetyGuard

    package init(safety: SafetyGuard) {
        self.safety = safety
    }

    package func scan(progress: WorkProgress? = nil) async -> [DeveloperCacheItem] {
        await DeveloperCache.allCases.concurrentCompactMap(progress: progress) { cache in
            let url = safety.layout.url(of: cache)
            guard let file = try? safety.cleanableFile(at: url, scope: .developerCache),
                  let size = FileInspector.size(of: url), size > 0
            else { return nil }
            return DeveloperCacheItem(cache: cache, file: file, size: size)
        }
        .sorted { $0.size > $1.size }
    }
}
