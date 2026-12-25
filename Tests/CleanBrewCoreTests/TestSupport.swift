@testable import CleanBrewCore
import Foundation

final class Sandbox {
    let layout: FileSystemLayout
    private let directory: URL

    init() throws {
        directory = FileManager.default.temporaryDirectory.appending(path: "CleanBrewTests-\(UUID().uuidString)")
        let home = directory.appending(path: "Users/test")
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        layout = FileSystemLayout(root: directory, home: home)
    }

    deinit {
        try? FileManager.default.removeItem(at: directory)
    }

    var trashDirectory: URL { layout.home.appending(path: ".Trash") }

    func library(_ path: String) -> URL { layout.userLibrary.appending(path: path) }
    func sharedLibrary(_ path: String) -> URL { layout.sharedLibrary.appending(path: path) }

    @discardableResult
    func makeFile(_ url: URL, contents: Data = Data("contenu".utf8)) throws -> URL {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try contents.write(to: url)
        return url
    }

    @discardableResult
    func makeDirectory(_ url: URL) throws -> URL {
        try makeFile(url.appending(path: "donnees"))
        return url
    }

    @discardableResult
    func makePropertyList(_ url: URL, _ values: [String: Any]) throws -> URL {
        try makeFile(url, contents: PropertyListSerialization.data(fromPropertyList: values, format: .xml, options: 0))
    }

    @discardableResult
    func makeApp(_ name: String, identifier: String, extra: [String: Any] = [:], embedded: [String] = []) throws -> AppIdentity {
        let url = layout.root.appending(path: "Applications/\(name).app")
        let info: [String: Any] = ["CFBundleIdentifier": identifier, "CFBundleName": name]
        try makePropertyList(url.appending(path: "Contents/Info.plist"), info.merging(extra) { $1 })
        for component in embedded {
            try makePropertyList(
                url.appending(path: "Contents/PlugIns/\(component).appex/Contents/Info.plist"),
                ["CFBundleIdentifier": component]
            )
        }
        guard let identity = BundleReader.identity(at: url) else { throw CocoaError(.fileReadCorruptFile) }
        return identity
    }
}

struct StubRuntime: ApplicationRuntime {
    var running: Set<String> = []
    var refusesToQuit = false
    var installed: [String: [URL]] = [:]

    func isRunning(_ app: AppIdentity) -> Bool { running.contains(app.bundleIdentifier) }
    func quit(_ app: AppIdentity) async -> Bool { !refusesToQuit }
    func installedLocations(ofIdentifier identifier: String) -> [URL] { installed[identifier] ?? [] }
}

struct FolderTrash: Trashing {
    let directory: URL

    func trash(_ url: URL) async throws -> URL? {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let destination = directory.appending(path: "\(UUID().uuidString)-\(url.lastPathComponent)")
        try FileManager.default.moveItem(at: url, to: destination)
        return destination
    }

    func trashAsAdministrator(_ urls: [URL]) async -> [URL: Result<URL, any Error>] { [:] }

    func restore(_ trashed: URL, to original: URL) async throws {
        try FileManager.default.moveItem(at: trashed, to: original)
    }
}

struct FailingTrash: Trashing {
    func trash(_ url: URL) async throws -> URL? { throw TrashError.notMoved }
    func trashAsAdministrator(_ urls: [URL]) async -> [URL: Result<URL, any Error>] { [:] }
    func restore(_ trashed: URL, to original: URL) async throws { throw TrashError.notMoved }
}

struct ProtectedTrash: Trashing {
    let system: SystemTrash

    func trash(_ url: URL) async throws -> URL? { throw TrashError.requiresAdministrator }
    func trashAsAdministrator(_ urls: [URL]) async -> [URL: Result<URL, any Error>] { await system.trashAsAdministrator(urls) }
    func restore(_ trashed: URL, to original: URL) async throws { try await system.restore(trashed, to: original) }
}

struct UnprivilegedAdministrator: CommandRunning {
    func events(for command: Command) -> AsyncThrowingStream<CommandEvent, any Error> {
        let shell = Command(executable: URL(filePath: "/bin/sh"), arguments: ["-c", command.arguments[3]])
        return ProcessRunner().events(for: shell)
    }
}

final class RecordingRunner: CommandRunning, @unchecked Sendable {
    private let lock = NSLock()
    private var recorded: [Command] = []
    private let respond: @Sendable (Command) -> CommandResult

    init(_ respond: @escaping @Sendable (Command) -> CommandResult = { _ in CommandResult() }) {
        self.respond = respond
    }

    var commands: [Command] { lock.withLock { recorded } }

    func events(for command: Command) -> AsyncThrowingStream<CommandEvent, any Error> {
        lock.withLock { recorded.append(command) }
        let result = respond(command)
        return AsyncThrowingStream { continuation in
            continuation.yield(.output(result.output))
            continuation.yield(.error(result.error))
            continuation.yield(.exit(result.status))
            continuation.finish()
        }
    }
}
