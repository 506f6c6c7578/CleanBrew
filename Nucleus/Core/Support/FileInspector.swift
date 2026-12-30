import Foundation

struct FileStatus: Sendable {
    let kind: FileInspector.Kind
    let fingerprint: FileFingerprint
    let size: Int64
    let allocatedSize: Int64
    let creation: Date
    let modification: Date
    let isDataless: Bool

    var stamp: DuplicateFile.Stamp { DuplicateFile.Stamp(fingerprint: fingerprint, size: size, modification: modification) }

    init(_ status: stat) {
        kind = FileInspector.Kind(mode: status.st_mode)
        fingerprint = FileFingerprint(device: status.st_dev, inode: status.st_ino)
        size = status.st_size
        allocatedSize = Int64(status.st_blocks) * 512
        creation = Date(status.st_birthtimespec)
        modification = Date(status.st_mtimespec)
        isDataless = status.st_flags & UInt32(SF_DATALESS) != 0
    }
}

package enum FileInspector {
    package enum Kind: Sendable {
        case directory
        case regularFile
        case symbolicLink
        case other

        init(mode: mode_t) {
            self = switch mode & S_IFMT {
            case S_IFDIR: .directory
            case S_IFREG: .regularFile
            case S_IFLNK: .symbolicLink
            default: .other
            }
        }
    }

    package static func canonicalPath(_ path: String) -> String? {
        guard let resolved = realpath(path, nil) else { return nil }
        defer { free(resolved) }
        return String(cString: resolved)
    }

    package static func kind(of path: String) -> Kind? {
        status(of: path).map { Kind(mode: $0.st_mode) }
    }

    static func fileStatus(of path: String) -> FileStatus? {
        status(of: path).map(FileStatus.init)
    }

    package static func exists(_ path: String) -> Bool {
        status(of: path) != nil
    }

    package static func enclosingApplication(of url: URL) -> URL? {
        let components = url.pathComponents
        guard let bundle = components.firstIndex(where: { $0.lowercased().hasSuffix(".app") }) else { return nil }
        return URL(filePath: NSString.path(withComponents: Array(components[...bundle])))
    }

    package static func isUnreadableDirectory(_ path: String) -> Bool {
        kind(of: path) == .directory && (try? FileManager.default.contentsOfDirectory(atPath: path)) == nil
    }

    package static func isMissing(_ path: String) -> Bool {
        var status = stat()
        guard lstat(path, &status) != 0, errno == ENOENT else { return false }
        return exists((path as NSString).deletingLastPathComponent)
    }

    package static func isOwnedByRoot(_ path: String) -> Bool {
        status(of: path)?.st_uid == 0
    }

    package static func fingerprint(of path: String) -> FileFingerprint? {
        status(of: path).map { FileFingerprint(device: $0.st_dev, inode: $0.st_ino) }
    }

    package static func children(of directory: URL) -> [URL] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        return names.map { directory.appending(path: $0) }
    }

    package static func latestModification(of url: URL) -> Date? {
        ([url] + (kind(of: url.path) == .directory ? children(of: url) : []))
            .compactMap { status(of: $0.path)?.st_mtimespec.tv_sec }
            .max()
            .map { Date(timeIntervalSince1970: TimeInterval($0)) }
    }

    package static func size(of url: URL) -> Int64? {
        let keys: Set<URLResourceKey> = [.totalFileAllocatedSizeKey, .isRegularFileKey]
        guard let kind = kind(of: url.path) else { return nil }
        guard kind == .directory else { return allocatedSize(of: url, keys: keys) }
        guard let enumerator = FileManager.default.enumerator(at: url, includingPropertiesForKeys: Array(keys))
        else { return nil }

        var total: Int64 = 0
        while let child = enumerator.nextObject() as? URL {
            if Task.isCancelled { return nil }
            total += allocatedSize(of: child, keys: keys)
        }
        return total
    }

    package static func availableURL(named name: String, suffix: String = "", in folder: URL) -> URL {
        let candidates = [name] + (2 ... 999).map { "\(name) \($0)" }
        let available = candidates.first { !exists(folder.appending(path: $0 + suffix).path) } ?? UUID().uuidString
        return folder.appending(path: available + suffix)
    }

    package static func isPath(_ path: String, inside directory: String) -> Bool {
        path.lowercased().hasPrefix(directory.lowercased() + "/")
    }

    private static func allocatedSize(of url: URL, keys: Set<URLResourceKey>) -> Int64 {
        guard let values = try? url.resourceValues(forKeys: keys), values.isRegularFile == true else { return 0 }
        return Int64(values.totalFileAllocatedSize ?? 0)
    }

    private static func status(of path: String) -> stat? {
        var status = stat()
        return lstat(path, &status) == 0 ? status : nil
    }
}

private extension Date {
    init(_ time: timespec) {
        self.init(timeIntervalSince1970: TimeInterval(time.tv_sec) + TimeInterval(time.tv_nsec) / 1_000_000_000)
    }
}
