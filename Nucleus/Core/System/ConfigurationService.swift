import CryptoKit
import Foundation

package struct ConfigurationChange: Codable, Identifiable, Hashable, Sendable {
    package enum Target: String, Codable, Sendable {
        case hosts
        case launchAgent
        case shellProfile
    }

    package let id: UUID
    package let date: Date
    package let target: Target
    package let path: String
    package let detail: String
    package let previousDigest: String
    package let currentDigest: String
    package var isUndone: Bool
}

package enum ConfigurationError: DescribedError, Equatable, Sendable {
    case unreadable
    case notAllowed
    case changed
    case backupFailed
    case backupMissing
    case notWritten

    package var message: LocalizedStringResource {
        switch self {
        case .unreadable: "Le fichier ne peut pas être lu"
        case .notAllowed: "Nucleus ne modifie pas ce fichier"
        case .changed: "Le fichier a changé entre-temps. Actualisez, puis recommencez."
        case .backupFailed: "La sauvegarde a échoué : rien n'a été modifié"
        case .backupMissing: "La sauvegarde est introuvable ou a été modifiée"
        case .notWritten: "Le fichier n'a pas pu être modifié"
        }
    }
}

package actor ConfigurationService {
    private static let maximumChanges = 200
    private static let maximumSize = 20_000_000
    private static let hostsInstaller = """
    set -e
    digest() { /usr/bin/env -i /usr/bin/shasum -a 256 < "$1" | /usr/bin/cut -c 1-64; }
    copy="$(/usr/bin/mktemp)"
    trap '/bin/rm -f "$copy"' EXIT
    /bin/cp "$1" "$copy"
    [ "$(digest "$copy")" = "$2" ]
    [ "$(digest "$3")" = "$4" ]
    /bin/cp "$copy" "$3"
    """

    private let layout: FileSystemLayout
    private let administrator: AdministratorRunner
    private let launchItems: LaunchItemService
    private let backups: URL
    private var store: EntryStore<ConfigurationChange>

    package init(layout: FileSystemLayout = .system, runner: any CommandRunning = ProcessRunner()) {
        self.layout = layout
        administrator = AdministratorRunner(runner: runner)
        launchItems = LaunchItemService(runner: runner)
        backups = layout.dataFolder.appending(path: "Backups")
        store = EntryStore(fileURL: layout.dataFolder.appending(path: "configuration.json"), maximumEntries: Self.maximumChanges)
    }

    package func changes() -> [ConfigurationChange] {
        store.entries()
    }

    package func hosts() throws -> HostsFile {
        guard let text = String(data: try contents(of: layout.hostsFile, .hosts), encoding: .utf8) else { throw ConfigurationError.unreadable }
        return HostsFile(text: text)
    }

    package nonisolated func configuration(of item: LaunchItem) throws -> LaunchConfiguration {
        guard let data = try? Data(contentsOf: item.file.url), let configuration = LaunchConfiguration(contents: data) else {
            throw ConfigurationError.unreadable
        }
        return configuration
    }

    package nonisolated func canEdit(_ item: LaunchItem) -> Bool {
        item.domain == .userAgent && isAllowed(item.file.url, .launchAgent)
    }

    package func replace(_ hosts: HostsFile, with updated: HostsFile, detail: String, dryRun: Bool) async throws {
        try await replace(layout.hostsFile, .hosts, expected: Data(hosts.text.utf8), with: Data(updated.text.utf8), detail: detail, dryRun: dryRun)
    }

    package func replace(_ configuration: LaunchConfiguration, with updated: LaunchConfiguration, of item: LaunchItem, dryRun: Bool) async throws {
        try await replace(
            item.file.url, .launchAgent, expected: configuration.contents, with: updated.contents, detail: item.label, dryRun: dryRun
        )
    }

    package func remove(_ removal: PathRemoval, dryRun: Bool) async throws -> ConfigurationChange? {
        let expected = try contents(of: removal.file, .shellProfile)
        guard let text = String(data: expected, encoding: .utf8) else { throw ConfigurationError.unreadable }
        guard let updated = ShellProfile(text: text).removing(removal) else { throw ConfigurationError.changed }
        return try await replace(removal.file, .shellProfile, expected: expected, with: Data(updated.utf8), detail: "- " + removal.text, dryRun: dryRun)
    }

    package func undo(_ change: ConfigurationChange, dryRun: Bool) async throws {
        let url = URL(filePath: change.path)
        guard let backup = try? Data(contentsOf: backupURL(of: change.id)), Self.digest(of: backup) == change.previousDigest else {
            throw ConfigurationError.backupMissing
        }
        let current = try contents(of: url, change.target)
        guard Self.digest(of: current) == change.currentDigest else { throw ConfigurationError.changed }
        if dryRun { return }
        do {
            try await write(backup, over: current, to: url, change.target)
        } catch {
            if (try? contents(of: url, change.target)) == backup { try markUndone(change) }
            throw error
        }
        try markUndone(change)
    }

    private func markUndone(_ change: ConfigurationChange) throws {
        try store.update { changes in
            changes.map { entry in
                var entry = entry
                if entry.id == change.id { entry.isUndone = true }
                return entry
            }
        }
    }

    @discardableResult
    private func replace(
        _ url: URL, _ target: ConfigurationChange.Target, expected: Data, with updated: Data, detail: String, dryRun: Bool
    ) async throws -> ConfigurationChange? {
        guard try contents(of: url, target) == expected else { throw ConfigurationError.changed }
        guard updated != expected, !dryRun else { return nil }
        let change = ConfigurationChange(
            id: UUID(), date: .now, target: target, path: url.path, detail: detail,
            previousDigest: Self.digest(of: expected), currentDigest: Self.digest(of: updated), isUndone: false
        )
        do {
            try save(expected, to: backupURL(of: change.id))
            try store.insert(change)
        } catch {
            throw ConfigurationError.backupFailed
        }
        do {
            try await write(updated, over: expected, to: url, target)
        } catch {
            if (try? contents(of: url, target)) != updated { forget(change) }
            throw error
        }
        removeForgottenBackups()
        return change
    }

    private func write(_ updated: Data, over current: Data, to url: URL, _ target: ConfigurationChange.Target) async throws {
        switch target {
        case .hosts: try await writeHosts(updated, over: current)
        case .launchAgent, .shellProfile: try updated.write(to: url, options: .atomic)
        }
        guard try contents(of: url, target) == updated else { throw ConfigurationError.notWritten }
        if target == .launchAgent { try await launchItems.reloadAgent(at: url) }
    }

    private func writeHosts(_ updated: Data, over current: Data) async throws {
        let staged = backups.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: staged) }
        try save(updated, to: staged)
        do {
            try await administrator.run(
                [
                    [
                        "/bin/sh", "-c", Self.hostsInstaller, "nucleus",
                        staged.path, Self.digest(of: updated), layout.hostsFile.path, Self.digest(of: current),
                    ],
                    ["/usr/bin/dscacheutil", "-flushcache"],
                    ["/usr/bin/killall", "-HUP", "mDNSResponder"],
                ],
                sequence: .stopAtFirstFailure,
                prompt: "Nucleus veut modifier le fichier hosts."
            )
        } catch AdministratorError.cancelled {
            throw AdministratorError.cancelled
        } catch {
            let found = try contents(of: layout.hostsFile, .hosts)
            if found == updated { return }
            throw found == current ? error : ConfigurationError.changed
        }
    }

    private func contents(of url: URL, _ target: ConfigurationChange.Target) throws -> Data {
        guard isAllowed(url, target) else { throw ConfigurationError.notAllowed }
        guard let data = try? Data(contentsOf: url), data.count <= Self.maximumSize else { throw ConfigurationError.unreadable }
        return data
    }

    private nonisolated func isAllowed(_ url: URL, _ target: ConfigurationChange.Target) -> Bool {
        guard FileInspector.kind(of: url.path) == .regularFile, FileInspector.canonicalPath(url.path) == url.path else { return false }
        switch target {
        case .hosts: return url.path == layout.hostsFile.path
        case .launchAgent:
            let agents = layout.directory(for: .launchAgents, isShared: false).url
            return url.deletingLastPathComponent().path == agents.path && url.pathExtension == "plist"
                && !LibraryEntryName(url.lastPathComponent).isApple
        case .shellProfile: return ShellProfile.isEditable(url, in: layout)
        }
    }

    private func save(_ data: Data, to url: URL) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]
        )
        try data.write(to: url, options: .withoutOverwriting)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    private func forget(_ change: ConfigurationChange) {
        try? store.update { $0.filter { $0.id != change.id } }
        try? FileManager.default.removeItem(at: backupURL(of: change.id))
    }

    private func removeForgottenBackups() {
        let known = Set(store.entries().map { backupURL(of: $0.id).lastPathComponent })
        for url in FileInspector.children(of: backups) where url.pathExtension == "bak" && !known.contains(url.lastPathComponent) {
            try? FileManager.default.removeItem(at: url)
        }
    }

    private func backupURL(of id: ConfigurationChange.ID) -> URL {
        backups.appending(path: id.uuidString + ".bak")
    }

    private static func digest(of data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}
