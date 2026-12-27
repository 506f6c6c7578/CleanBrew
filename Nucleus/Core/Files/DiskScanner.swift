import Foundation

package struct DiskNode: Identifiable, Hashable, Sendable {
    package enum Kind: Hashable, Sendable {
        case folder
        case file
        case locked
        case remainder(count: Int)
    }

    package let id: String
    package let name: String
    package let kind: Kind
    package let size: Int64
    package let children: [DiskNode]

    package var url: URL { URL(filePath: id) }
    package var isMeasured: Bool { size > 0 || !holdsLockedFolders }
    fileprivate let holdsLockedFolders: Bool

    fileprivate init(id: String, name: String, kind: Kind, size: Int64, children: [DiskNode] = []) {
        self.id = id
        self.name = name
        self.kind = kind
        self.size = size
        self.children = children
        holdsLockedFolders = kind == .locked || children.contains(where: \.holdsLockedFolders)
    }

    fileprivate var lockedPaths: [String] {
        guard holdsLockedFolders else { return [] }
        return kind == .locked ? [id] : children.flatMap(\.lockedPaths)
    }

    fileprivate func resolved(with sizes: [String: Int64]) -> DiskNode {
        guard holdsLockedFolders else { return self }
        if kind == .locked { return DiskNode(id: id, name: name, kind: .folder, size: sizes[id] ?? 0) }
        let resolved = children.map { $0.resolved(with: sizes) }.filter { $0.size > 0 }
        let added = resolved.reduce(0) { $0 + $1.size } - children.reduce(0) { $0 + $1.size }
        let ordered = resolved.filter { !$0.isRemainder }.sorted(by: Self.isLarger) + resolved.filter(\.isRemainder)
        return DiskNode(id: id, name: name, kind: kind, size: size + added, children: ordered)
    }

    fileprivate static func isLarger(_ first: DiskNode, than second: DiskNode) -> Bool {
        (first.size, second.name) > (second.size, first.name)
    }

    private var isRemainder: Bool {
        if case .remainder = kind { true } else { false }
    }
}

package struct DiskScan: Sendable {
    package let root: DiskNode
    package let lockedCount: Int
    package let protectedCount: Int

    package var unreadableCount: Int { lockedCount + protectedCount }

    fileprivate init(root: DiskNode, protectedCount: Int) {
        self.root = root
        self.protectedCount = protectedCount
        lockedCount = root.lockedPaths.count
    }
}

package enum DiskScannerError: DescribedError, Sendable {
    case unreadable

    package var message: LocalizedStringResource { "Ce dossier ne peut pas être lu" }
}

package struct DiskScanner: Sendable {
    private struct Measure: Sendable {
        var node: DiskNode
        var protectedCount: Int
    }

    private enum ReadFailure: Error {
        case cancelled
        case locked
        case protected
    }

    private struct Contents {
        var folders: [String] = []
        var files: [DiskNode] = []
    }

    private static let maximumChildren = 40
    private static let blockSize: Int64 = 1024
    private static let detailedSize: Int64 = 1_000_000
    private static let parallelDepth = 3
    private static let excludedPaths: Set<String> = ["/System/Volumes", "/Volumes", "/dev"]
    private static let dataVolume = "/System/Volumes/Data"

    private let layout: FileSystemLayout
    private let administrator: AdministratorRunner

    package init(layout: FileSystemLayout = .system, runner: any CommandRunning = ProcessRunner()) {
        self.layout = layout
        administrator = AdministratorRunner(runner: runner)
    }

    package func scan(_ folder: URL, progress: WorkProgress? = nil) async throws -> DiskScan {
        guard let path = FileInspector.canonicalPath(folder.path), FileInspector.kind(of: path) == .directory,
              !FileInspector.isUnreadableDirectory(path)
        else { throw DiskScannerError.unreadable }
        progress?.start(.files, total: expectedItemCount(in: path))
        let measure = await Self.measure(path, depth: 0, progress: progress)
        try Task.checkCancellation()
        return DiskScan(root: measure.node, protectedCount: measure.protectedCount)
    }

    package func measureLockedFolders(of scan: DiskScan) async throws -> DiskScan {
        let paths = scan.root.lockedPaths
        guard !paths.isEmpty else { return scan }
        let output = try await administrator.run(
            [["/usr/bin/du", "-s", "-k", "--"] + paths, ["/usr/bin/true"]],
            sequence: .runAll,
            prompt: "Nucleus veut mesurer les dossiers réservés à l'administrateur. Rien ne sera modifié."
        )
        let sizes = Self.sizes(in: output, of: Set(paths))
        return DiskScan(root: scan.root.resolved(with: sizes), protectedCount: scan.protectedCount + paths.count - sizes.count)
    }

    private static func sizes(in output: String, of paths: Set<String>) -> [String: Int64] {
        output.split(whereSeparator: \.isNewline).reduce(into: [:]) { sizes, line in
            let fields = line.split(separator: "\t", maxSplits: 1)
            guard fields.count == 2, let blocks = Int64(fields[0].trimmingCharacters(in: .whitespaces)), paths.contains(String(fields[1])) else { return }
            sizes[String(fields[1])] = blocks * blockSize
        }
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
        switch contents(of: path, progress: progress) {
        case let .failure(failure): return unreadable(path, failure)
        case let .success(contents):
            let folders = await contents.folders.concurrentCompactMap { await measure($0, depth: depth + 1, progress: progress) }
            return combine(path, files: contents.files, folders: folders, minimumSize: depth == 0 ? 0 : detailedSize)
        }
    }

    private static func measure(_ path: String, progress: WorkProgress?) -> Measure {
        switch contents(of: path, progress: progress) {
        case let .failure(failure): unreadable(path, failure)
        case let .success(contents): combine(path, files: contents.files, folders: contents.folders.map { measure($0, progress: progress) })
        }
    }

    private static func unreadable(_ path: String, _ failure: ReadFailure) -> Measure {
        Measure(node: node(path, kind: failure == .locked ? .locked : .folder, size: 0), protectedCount: failure == .protected ? 1 : 0)
    }

    private static func contents(of path: String, progress: WorkProgress?) -> Result<Contents, ReadFailure> {
        guard !Task.isCancelled else { return .failure(.cancelled) }
        guard let stream = opendir(path) else { return .failure(errno == EACCES ? .locked : .protected) }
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
        return .success(contents)
    }

    private static func combine(_ path: String, files: [DiskNode], folders: [Measure], minimumSize: Int64 = detailedSize) -> Measure {
        let children = (files + folders.map(\.node)).filter { $0.size > 0 || $0.holdsLockedFolders }.sorted(by: DiskNode.isLarger)
        let size = children.reduce(0) { $0 + $1.size }
        let largest = size < minimumSize ? [] : Array(children.prefix(maximumChildren).prefix { $0.size >= minimumSize })
        let others = children.dropFirst(largest.count)
        let detailed = largest + others.filter(\.holdsLockedFolders)
        let remainder = others.filter { !$0.holdsLockedFolders }
        let grouped = detailed.isEmpty || remainder.isEmpty ? [] : [DiskNode(
            id: path + "/", name: "", kind: .remainder(count: remainder.count), size: remainder.reduce(0) { $0 + $1.size }
        )]
        return Measure(
            node: node(path, kind: .folder, size: size, children: detailed + grouped),
            protectedCount: folders.reduce(0) { $0 + $1.protectedCount }
        )
    }

    private static func node(_ path: String, kind: DiskNode.Kind, size: Int64, children: [DiskNode] = []) -> DiskNode {
        DiskNode(id: path, name: (path as NSString).lastPathComponent, kind: kind, size: size, children: children)
    }
}
