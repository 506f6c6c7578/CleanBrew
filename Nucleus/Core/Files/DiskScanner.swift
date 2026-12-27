import Foundation

package struct DiskNode: Identifiable, Hashable, Sendable {
    package enum Kind: Hashable, Sendable {
        case folder
        case file
        case remainder(count: Int)
    }

    package let id: String
    package let name: String
    package let kind: Kind
    package let size: Int64
    package let children: [DiskNode]

    package var url: URL { URL(filePath: id) }
}

package struct DiskScan: Sendable {
    package let root: DiskNode
    package let unreadableCount: Int
}

package enum DiskScannerError: DescribedError, Sendable {
    case unreadable

    package var message: LocalizedStringResource { "Ce dossier ne peut pas être lu" }
}

package struct DiskScanner: Sendable {
    private struct Measure: Sendable {
        var node: DiskNode
        var unreadableCount: Int
    }

    private struct Contents {
        var folders: [String] = []
        var files: [DiskNode] = []
    }

    private static let maximumChildren = 40
    private static let detailedSize: Int64 = 1_000_000
    private static let parallelDepth = 3
    private static let excludedPaths: Set<String> = ["/System/Volumes", "/Volumes", "/dev"]
    private static let dataVolume = "/System/Volumes/Data"

    private let layout: FileSystemLayout

    package init(layout: FileSystemLayout = .system) {
        self.layout = layout
    }

    package func scan(_ folder: URL, progress: WorkProgress? = nil) async throws -> DiskScan {
        guard let path = FileInspector.canonicalPath(folder.path), FileInspector.kind(of: path) == .directory,
              !FileInspector.isUnreadableDirectory(path)
        else { throw DiskScannerError.unreadable }
        progress?.start(.files, total: expectedItemCount(in: path))
        let measure = await Self.measure(path, depth: 0, progress: progress)
        try Task.checkCancellation()
        return DiskScan(root: measure.node, unreadableCount: measure.unreadableCount)
    }

    private func expectedItemCount(in path: String) -> Int64? {
        let volumes = switch path {
        case layout.root.path: [path, Self.dataVolume]
        case layout.home.path: [path]
        default: [String]()
        }
        let counts = volumes.compactMap(VolumeCapacity.itemCount)
        return counts.isEmpty ? nil : counts.reduce(0, +)
    }

    private static func measure(_ path: String, depth: Int, progress: WorkProgress?) async -> Measure {
        guard depth < parallelDepth else { return measure(path, progress: progress) }
        guard let contents = contents(of: path, progress: progress) else { return unreadable(path) }
        let folders = await contents.folders.concurrentCompactMap { await measure($0, depth: depth + 1, progress: progress) }
        return combine(path, files: contents.files, folders: folders, minimumSize: depth == 0 ? 0 : detailedSize)
    }

    private static func measure(_ path: String, progress: WorkProgress?) -> Measure {
        guard let contents = contents(of: path, progress: progress) else { return unreadable(path) }
        return combine(path, files: contents.files, folders: contents.folders.map { measure($0, progress: progress) })
    }

    private static func unreadable(_ path: String) -> Measure {
        Measure(node: node(path, kind: .folder, size: 0), unreadableCount: Task.isCancelled ? 0 : 1)
    }

    private static func contents(of path: String, progress: WorkProgress?) -> Contents? {
        guard !Task.isCancelled, let stream = opendir(path) else { return nil }
        defer { closedir(stream) }
        var contents = Contents()
        var count: Int64 = 0
        defer { progress?.advance(by: count) }
        let prefix = path == "/" ? "/" : path + "/"
        while let entry = readdir(stream) {
            let name = withUnsafeBytes(of: entry.pointee.d_name) { String(decoding: $0.prefix(Int(entry.pointee.d_namlen)), as: UTF8.self) }
            guard name != ".", name != ".." else { continue }
            var status = stat()
            guard fstatat(dirfd(stream), name, &status, AT_SYMLINK_NOFOLLOW) == 0 else { continue }
            count += 1
            let file = FileStatus(status)
            let child = prefix + name
            if file.kind == .directory {
                if !file.isDataless, !excludedPaths.contains(child) { contents.folders.append(child) }
            } else {
                contents.files.append(node(child, kind: .file, size: file.allocatedSize))
            }
        }
        return contents
    }

    private static func combine(_ path: String, files: [DiskNode], folders: [Measure], minimumSize: Int64 = detailedSize) -> Measure {
        let children = (files + folders.map(\.node)).filter { $0.size > 0 }.sorted { ($0.size, $1.name) > ($1.size, $0.name) }
        let size = children.reduce(0) { $0 + $1.size }
        let detailed = size < minimumSize ? [] : Array(children.prefix(maximumChildren).prefix { $0.size >= minimumSize })
        let remainder = children.dropFirst(detailed.count)
        let grouped = detailed.isEmpty || remainder.isEmpty ? [] : [DiskNode(
            id: path + "/", name: "", kind: .remainder(count: remainder.count), size: remainder.reduce(0) { $0 + $1.size }, children: []
        )]
        return Measure(
            node: node(path, kind: .folder, size: size, children: detailed + grouped),
            unreadableCount: folders.reduce(0) { $0 + $1.unreadableCount }
        )
    }

    private static func node(_ path: String, kind: DiskNode.Kind, size: Int64, children: [DiskNode] = []) -> DiskNode {
        DiskNode(id: path, name: (path as NSString).lastPathComponent, kind: kind, size: size, children: children)
    }
}
