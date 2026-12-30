import Foundation

struct ArchiveWorkspace: Sendable {
    private static let reservedSpace: Int64 = 300_000_000
    private static let checkInterval: Duration = .seconds(1)
    private static let removalAttempts = 10
    private static let folderPermissions: mode_t = 0o700
    private static let specialPermissions: mode_t = 0o7000

    let folder: URL
    let output: URL

    init(near destination: URL) throws {
        do {
            folder = try FileManager.default.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: destination, create: true)
        } catch {
            throw ArchiveError.notWritable
        }
        output = folder.appending(path: "output")
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: false)
    }

    static func with<Result: Sendable>(near destination: URL, _ operation: (ArchiveWorkspace) async throws -> Result) async throws -> Result {
        let workspace = try ArchiveWorkspace(near: destination)
        do {
            let result = try await operation(workspace)
            await workspace.remove()
            return result
        } catch {
            await workspace.remove()
            throw error
        }
    }

    static func ensureSpace(for size: Int64, at destination: URL) throws {
        guard size <= VolumeCapacity.writableSpace(at: destination) - reservedSpace else {
            throw ArchiveError.insufficientSpace(needed: size)
        }
    }

    func watchingSpace<Result: Sendable>(_ operation: @escaping @Sendable () async throws -> Result) async throws -> Result {
        try await withThrowingTaskGroup(of: Result?.self) { group in
            group.addTask { try await operation() }
            group.addTask {
                while true {
                    try await Task.sleep(for: Self.checkInterval)
                    guard VolumeCapacity.writableSpace(at: folder) > Self.reservedSpace else {
                        throw ArchiveError.insufficientSpace(needed: Self.reservedSpace)
                    }
                }
            }
            defer { group.cancelAll() }
            guard let result = try await group.next() ?? nil else { throw CancellationError() }
            return result
        }
    }

    func remove() async {
        let folder = folder
        await Task.detached {
            for _ in 0 ..< Self.removalAttempts {
                try? FileManager.default.removeItem(at: folder)
                guard FileInspector.exists(folder.path) else { return }
                try? await Task.sleep(for: .milliseconds(100))
            }
        }.value
    }

    func secure(quarantine: [UInt8]?) throws -> (container: URL, fileCount: Int, refused: [String]) {
        try? FileManager.default.removeItem(at: output.appending(path: ArchiveListing.macMetadataFolder))
        let roots = FileInspector.children(of: output)
        let container = roots.count == 1 ? roots[0] : output
        var refused: [String] = []
        var fileCount = 0
        var pending = roots.map { (url: $0, path: $0.lastPathComponent, allowedParents: container == output ? 0 : -1) }
        while let item = pending.popLast() {
            try Task.checkCancellation()
            guard let kind = FileInspector.kind(of: item.url.path) else { continue }
            switch kind {
            case .directory:
                try protect(item.url, isFolder: true, quarantine: quarantine)
                pending += try FileManager.default.contentsOfDirectory(atPath: item.url.path).map {
                    (url: item.url.appending(path: $0), path: item.path + "/" + $0, allowedParents: item.allowedParents + 1)
                }
            case .regularFile:
                fileCount += 1
                try protect(item.url, isFolder: false, quarantine: quarantine)
            case .symbolicLink where isSafeLink(item.url, allowedParents: item.allowedParents):
                fileCount += 1
            case .symbolicLink, .other:
                refused.append(item.path)
                try FileManager.default.removeItem(at: item.url)
            }
        }
        return (container, fileCount, refused)
    }

    private func isSafeLink(_ link: URL, allowedParents: Int) -> Bool {
        guard let target = try? FileManager.default.destinationOfSymbolicLink(atPath: link.path) else { return false }
        return ArchiveLink.staysInside(target, allowedParents: allowedParents)
    }

    private func protect(_ url: URL, isFolder: Bool, quarantine: [UInt8]?) throws {
        var status = stat()
        guard lstat(url.path, &status) == 0 else { throw ArchiveError.damaged }
        let mode = status.st_mode & ~(S_IFMT | Self.specialPermissions)
        let required = isFolder ? Self.folderPermissions : mode_t(S_IRUSR | S_IWUSR)
        let isChanged = status.st_mode & Self.specialPermissions != 0 || mode & required != required
        if isChanged { chmod(url.path, mode | required) }
        if let quarantine, !QuarantineRecord.write(quarantine, to: url.path) { throw ArchiveError.notQuarantined }
        if isChanged, !isFolder { chmod(url.path, mode) }
    }
}
