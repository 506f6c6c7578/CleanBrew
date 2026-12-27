import Foundation

package struct LargeFileInventory: Sendable {
    package static let minimumSize: Int64 = 100_000_000
    private static let keys: Set<URLResourceKey> = [
        .isRegularFileKey, .isDirectoryKey, .totalFileAllocatedSizeKey, .addedToDirectoryDateKey, .contentModificationDateKey,
    ]

    private let safety: SafetyGuard
    private let minimumSize: Int64

    package init(safety: SafetyGuard, minimumSize: Int64 = LargeFileInventory.minimumSize) {
        self.safety = safety
        self.minimumSize = minimumSize
    }

    package func scan(progress: WorkProgress? = nil) async -> [LargeFile] {
        progress?.start(.files)
        return await SafetyGuard.personalFileFolders.concurrentCompactMap {
            files(in: safety.layout.home.appending(path: $0), progress: progress)
        }
            .flatMap { $0 }
            .sorted { $0.size > $1.size }
    }

    package func unreadableFolders() -> [String] {
        SafetyGuard.personalFileFolders.filter { FileInspector.isUnreadableDirectory(safety.layout.home.appending(path: $0).path) }
    }

    private func files(in folder: URL, progress: WorkProgress?) -> [LargeFile] {
        guard let enumerator = FileManager.default.enumerator(
            at: folder,
            includingPropertiesForKeys: Array(Self.keys),
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) else { return [] }
        var files: [LargeFile] = []
        while !Task.isCancelled, let url = enumerator.nextObject() as? URL {
            progress?.advance()
            guard let values = try? url.resourceValues(forKeys: Self.keys) else { continue }
            if values.isDirectory == true, ProjectArtifact(rawValue: url.lastPathComponent) != nil {
                enumerator.skipDescendants()
                continue
            }
            guard values.isRegularFile == true,
                  let size = values.totalFileAllocatedSize.map(Int64.init), size >= minimumSize,
                  let file = try? safety.cleanableFile(at: url, scope: .personalFile)
            else { continue }
            files.append(LargeFile(
                file: file,
                kind: LargeFile.Kind(fileExtension: url.pathExtension),
                size: size,
                dateAdded: values.addedToDirectoryDate ?? values.contentModificationDate
            ))
        }
        return files
    }
}
