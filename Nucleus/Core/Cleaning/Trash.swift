import Foundation

package enum TrashError: DescribedError, Equatable, Sendable {
    case requiresAdministrator
    case unavailable
    case notMoved
    case untrustedItem

    package var message: LocalizedStringResource {
        switch self {
        case .requiresAdministrator: "Cette opération exige un administrateur"
        case .unavailable: "La Corbeille est inaccessible"
        case .notMoved: "L'élément n'a pas pu être déplacé"
        case .untrustedItem: "L'élément de la Corbeille n'appartient plus au système : il ne peut pas être restauré"
        }
    }
}

package protocol Trashing: Sendable {
    func trash(_ url: URL) async throws -> URL?
    func trashAsAdministrator(_ urls: [URL]) async -> [URL: Result<URL, any Error>]
    func restore(_ trashed: URL, to original: URL) async throws
}

package struct SystemTrash: Trashing {
    private struct Move {
        let source: URL
        let destination: URL
        let fingerprint: FileFingerprint

        var isComplete: Bool {
            !FileInspector.exists(source.path) && FileInspector.fingerprint(of: destination.path) == fingerprint
        }
    }

    private let layout: FileSystemLayout
    private let administrator: AdministratorRunner

    package init(layout: FileSystemLayout = .system, runner: any CommandRunning = ProcessRunner()) {
        self.layout = layout
        administrator = AdministratorRunner(runner: runner)
    }

    package func trash(_ url: URL) async throws -> URL? {
        do {
            var destination: NSURL?
            try FileManager.default.trashItem(at: url, resultingItemURL: &destination)
            return destination as URL?
        } catch let error as CocoaError where error.isPermissionFailure && isAdministratorLocation(url) {
            throw TrashError.requiresAdministrator
        }
    }

    package func trashAsAdministrator(_ urls: [URL]) async -> [URL: Result<URL, any Error>] {
        var reserved: Set<String> = []
        let moves = urls.compactMap { url -> Move? in
            guard FileInspector.kind(of: layout.trash.path) == .directory,
                  let fingerprint = FileInspector.fingerprint(of: url.path)
            else { return nil }
            let destination = availableDestination(for: url, reserved: reserved)
            reserved.insert(destination.path.lowercased())
            return Move(source: url, destination: destination, fingerprint: fingerprint)
        }
        let failure = await perform(moves, prompt: "Nucleus veut mettre à la Corbeille des éléments protégés.")
        let results = moves.map { move -> (URL, Result<URL, any Error>) in
            (move.source, move.isComplete ? .success(move.destination) : .failure(failure ?? TrashError.notMoved))
        }
        return Dictionary(uniqueKeysWithValues: results)
            .merging(urls.map { ($0, .failure(TrashError.unavailable)) }) { known, _ in known }
    }

    package func restore(_ trashed: URL, to original: URL) async throws {
        do {
            try FileManager.default.moveItem(at: trashed, to: original)
        } catch let error as CocoaError where error.isPermissionFailure && isAdministratorLocation(original) {
            guard FileInspector.isOwnedByRoot(trashed.path), let fingerprint = FileInspector.fingerprint(of: trashed.path) else {
                throw TrashError.untrustedItem
            }
            let move = Move(source: trashed, destination: original, fingerprint: fingerprint)
            let failure = await perform([move], prompt: "Nucleus veut restaurer un élément protégé.")
            guard move.isComplete else { throw failure ?? TrashError.notMoved }
        }
    }

    private func perform(_ moves: [Move], prompt: LocalizedStringResource) async -> (any Error)? {
        guard !moves.isEmpty else { return nil }
        let commands = moves.map { ["/bin/mv", "-n", "-h", $0.source.path, $0.destination.path] }
        do {
            try await administrator.run(commands, sequence: .runAll, prompt: prompt)
            return nil
        } catch {
            return error
        }
    }

    private func availableDestination(for url: URL, reserved: Set<String>) -> URL {
        let name = url.deletingPathExtension().lastPathComponent
        let suffix = url.pathExtension.isEmpty ? "" : "." + url.pathExtension
        let preferred = layout.trash.appending(path: url.lastPathComponent)
        guard FileInspector.exists(preferred.path) || reserved.contains(preferred.path.lowercased()) else { return preferred }
        return layout.trash.appending(path: "\(name) \(UUID().uuidString.prefix(8))\(suffix)")
    }

    private func isAdministratorLocation(_ url: URL) -> Bool {
        ([layout.sharedLibrary] + layout.applicationDirectories).contains {
            FileInspector.isPath(url.path, inside: $0.path)
        }
    }
}

private extension CocoaError {
    var isPermissionFailure: Bool {
        [.fileWriteNoPermission, .fileReadNoPermission].contains(code)
    }
}
