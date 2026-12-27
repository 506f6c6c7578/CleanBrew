import CryptoKit
import Foundation

package struct DuplicateFile: Identifiable, Hashable, Sendable {
    package struct Stamp: Hashable, Sendable {
        let fingerprint: FileFingerprint
        let size: Int64
        let modification: Date
    }

    package let file: CleanableFile
    package let group: String
    package let size: Int64
    package let creationDate: Date?
    package let stamp: Stamp
    package var isOriginal: Bool

    package var id: String { file.url.path }
}

package enum DuplicateFinderError: DescribedError, Sendable {
    case folderNotAllowed

    package var message: LocalizedStringResource {
        "Choisissez un dossier situé dans Bureau, Documents, Téléchargements, Vidéos, Musique ou Images, hors d'un dépôt Git."
    }
}

package struct DuplicateFinder: Sendable {
    private struct Candidate: Sendable {
        let url: URL
        let status: FileStatus
    }

    package static let minimumSize: Int64 = 100_000
    private static let sampleSize = 4096
    private static let chunkSize = 1 << 20

    private let safety: SafetyGuard
    private let minimumSize: Int64

    package init(safety: SafetyGuard, minimumSize: Int64 = DuplicateFinder.minimumSize) {
        self.safety = safety
        self.minimumSize = minimumSize
    }

    package var defaultFolders: [URL] {
        SafetyGuard.duplicateFolders.map { safety.layout.home.appending(path: $0) }
    }

    package func validate(folder: URL) throws -> URL {
        guard let path = FileInspector.canonicalPath(folder.path), FileInspector.kind(of: path) == .directory,
              defaultFolders.contains(where: { $0.path == path || FileInspector.isPath(path, inside: $0.path) }),
              !GitRepository.contains(URL(filePath: path), home: safety.layout.home)
        else { throw DuplicateFinderError.folderNotAllowed }
        return URL(filePath: path)
    }

    package func unreadableFolders(among folders: [URL]) -> [String] {
        folders.filter { FileInspector.isUnreadableDirectory($0.path) }.map(\.lastPathComponent)
    }

    package func scan(_ folders: [URL], progress: WorkProgress? = nil) async -> [DuplicateFile] {
        progress?.start(.files)
        let candidates = await folders.concurrentCompactMap { candidates(in: $0, progress: progress) }.flatMap { $0 }
        let distinct = Dictionary(candidates.map { ($0.status.fingerprint, $0) }) { first, _ in first }.values
        let sameSize = Dictionary(grouping: distinct, by: \.status.size).values.filter { $0.count > 1 }.flatMap { $0 }
        let sameSample = await matching(sameSize) { Self.sample(of: $0.url, size: $0.status.size) }
        progress?.start(.bytes, total: sameSample.reduce(0) { $0 + $1.candidate.status.size })
        let identical = await matching(sameSample) { Self.digest(of: $0.url, progress: progress) }
        return Dictionary(grouping: identical, by: \.digest)
            .flatMap { digest, copies in files(in: copies.map(\.candidate), group: digest) }
            .sorted { ($0.size, $1.group, $0.isOriginal ? 1 : 0, $1.id) > ($1.size, $0.group, $1.isOriginal ? 1 : 0, $0.id) }
    }

    package static func refused(_ selection: [DuplicateFile], among files: [DuplicateFile]) -> [CleaningOutcome] {
        let selected = Set(selection.map(\.id))
        let intact = Dictionary(grouping: files.filter { !selected.contains($0.id) && isUnchanged($0) }, by: \.group)
        return selection.filter { intact[$0.group] == nil || !isUnchanged($0) }.map {
            CleaningOutcome(url: $0.file.url, result: .refused(String(localized: "Aucune copie identique n'est restée intacte depuis l'analyse")))
        }
    }

    private static func isUnchanged(_ file: DuplicateFile) -> Bool {
        FileInspector.fileStatus(of: file.file.url.path)?.stamp == file.stamp
    }

    private func candidates(in folder: URL, progress: WorkProgress?) -> [Candidate] {
        guard let enumerator = FileManager.default.enumerator(
            at: folder, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) else { return [] }
        var candidates: [Candidate] = []
        while !Task.isCancelled, let url = enumerator.nextObject() as? URL {
            progress?.advance()
            guard let status = FileInspector.fileStatus(of: url.path) else { continue }
            if status.kind == .directory {
                let isExcluded = status.isDataless || ProjectArtifact(rawValue: url.lastPathComponent) != nil
                    || FileInspector.exists(url.appending(path: ".git").path)
                if isExcluded { enumerator.skipDescendants() }
            } else if status.kind == .regularFile, status.size >= minimumSize, !status.isDataless {
                candidates.append(Candidate(url: url, status: status))
            }
        }
        return candidates
    }

    private func matching(
        _ candidates: [Candidate], by digest: @escaping @Sendable (Candidate) -> String?
    ) async -> [(candidate: Candidate, digest: String)] {
        let digests = await candidates.concurrentCompactMap { candidate in digest(candidate).map { (candidate: candidate, digest: $0) } }
        return Dictionary(grouping: digests) { "\($0.candidate.status.size)-\($0.digest)" }.values.filter { $0.count > 1 }.flatMap { $0 }
    }

    private func matching(
        _ candidates: [(candidate: Candidate, digest: String)], by digest: @escaping @Sendable (Candidate) -> String?
    ) async -> [(candidate: Candidate, digest: String)] {
        await matching(candidates.map(\.candidate), by: digest)
    }

    private func files(in copies: [Candidate], group: String) -> [DuplicateFile] {
        let files = copies.compactMap { copy -> DuplicateFile? in
            guard let file = try? safety.cleanableFile(at: copy.url, scope: .duplicate), file.fingerprint == copy.status.fingerprint else { return nil }
            return DuplicateFile(
                file: file, group: group, size: copy.status.size, creationDate: copy.status.creation, stamp: copy.status.stamp, isOriginal: false
            )
        }
        .sorted { ($0.creationDate ?? .distantFuture, $0.id) < ($1.creationDate ?? .distantFuture, $1.id) }
        guard files.count > 1 else { return [] }
        return files.enumerated().map { index, file in
            var file = file
            file.isOriginal = index == 0
            return file
        }
    }

    private static func sample(of url: URL, size: Int64) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        guard let head = try? handle.read(upToCount: sampleSize),
              (try? handle.seek(toOffset: UInt64(max(0, size - Int64(sampleSize))))) != nil,
              let tail = try? handle.read(upToCount: sampleSize)
        else { return nil }
        return SHA256.hash(data: head + tail).description
    }

    private static func digest(of url: URL, progress: WorkProgress?) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        var hash = SHA256()
        while !Task.isCancelled {
            let isFinished: Bool? = autoreleasepool {
                do {
                    guard let chunk = try handle.read(upToCount: chunkSize), !chunk.isEmpty else { return true }
                    hash.update(data: chunk)
                    progress?.advance(by: Int64(chunk.count))
                    return false
                } catch {
                    return nil
                }
            }
            guard let isFinished else { return nil }
            if isFinished { return hash.finalize().map { String(format: "%02x", $0) }.joined() }
        }
        return nil
    }
}
