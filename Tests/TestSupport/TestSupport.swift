import Foundation
import NucleusCore

package final class Sandbox {
    package let layout: FileSystemLayout
    private let directory: URL

    package init() throws {
        directory = FileManager.default.temporaryDirectory.appending(path: "NucleusTests-\(UUID().uuidString)")
        let home = directory.appending(path: "Users/test")
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        layout = FileSystemLayout(root: directory, home: home)
    }

    deinit {
        try? FileManager.default.removeItem(at: directory)
    }

    package var trashDirectory: URL { layout.home.appending(path: ".Trash") }

    package func library(_ path: String) -> URL { layout.userLibrary.appending(path: path) }
    package func sharedLibrary(_ path: String) -> URL { layout.sharedLibrary.appending(path: path) }

    @discardableResult
    package func makeFile(_ url: URL, contents: Data = Data("contenu".utf8)) throws -> URL {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try contents.write(to: url)
        return url
    }

    @discardableResult
    package func makeDirectory(_ url: URL) throws -> URL {
        try makeFile(url.appending(path: "donnees"))
        return url
    }

    @discardableResult
    package func makePropertyList(_ url: URL, _ values: [String: Any]) throws -> URL {
        try makeFile(url, contents: PropertyListSerialization.data(fromPropertyList: values, format: .xml, options: 0))
    }

    @discardableResult
    package func makeApp(_ name: String, identifier: String, extra: [String: Any] = [:], embedded: [String] = []) throws -> AppIdentity {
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

package struct StubRuntime: ApplicationRuntime {
    package var running: Set<String> = []
    package var refusesToQuit = false
    package var installed: [String: [URL]] = [:]

    package init(running: Set<String> = [], refusesToQuit: Bool = false, installed: [String: [URL]] = [:]) {
        self.running = running
        self.refusesToQuit = refusesToQuit
        self.installed = installed
    }

    package func isRunning(_ app: AppIdentity) -> Bool { running.contains(app.bundleIdentifier) }
    package func quit(_ app: AppIdentity) async -> Bool { !refusesToQuit }
    package func installedLocations(ofIdentifier identifier: String) -> [URL] { installed[identifier] ?? [] }
}

package struct FolderTrash: Trashing {
    package let directory: URL

    package init(directory: URL) {
        self.directory = directory
    }

    package func trash(_ url: URL) async throws -> URL? {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let destination = directory.appending(path: "\(UUID().uuidString)-\(url.lastPathComponent)")
        try FileManager.default.moveItem(at: url, to: destination)
        return destination
    }

    package func trashAsAdministrator(_ urls: [URL]) async -> [URL: Result<URL, any Error>] { [:] }

    package func restore(_ trashed: URL, to original: URL) async throws {
        try FileManager.default.moveItem(at: trashed, to: original)
    }
}

package struct FailingTrash: Trashing {
    package init() {}

    package func trash(_ url: URL) async throws -> URL? { throw TrashError.notMoved }
    package func trashAsAdministrator(_ urls: [URL]) async -> [URL: Result<URL, any Error>] { [:] }
    package func restore(_ trashed: URL, to original: URL) async throws { throw TrashError.notMoved }
}

package struct ProtectedTrash: Trashing {
    package let system: SystemTrash

    package init(system: SystemTrash) {
        self.system = system
    }

    package func trash(_ url: URL) async throws -> URL? { throw TrashError.requiresAdministrator }
    package func trashAsAdministrator(_ urls: [URL]) async -> [URL: Result<URL, any Error>] { await system.trashAsAdministrator(urls) }
    package func restore(_ trashed: URL, to original: URL) async throws { try await system.restore(trashed, to: original) }
}

package struct UnprivilegedAdministrator: CommandRunning {
    package init() {}

    package func events(for command: Command) -> AsyncThrowingStream<CommandEvent, any Error> {
        let shell = Command(executable: URL(filePath: "/bin/sh"), arguments: ["-c", command.arguments[3]])
        return ProcessRunner().events(for: shell)
    }
}

package final class RecordingRunner: CommandRunning, @unchecked Sendable {
    private let lock = NSLock()
    private var recorded: [Command] = []
    private let respond: @Sendable (Command) -> CommandResult

    package init(_ respond: @escaping @Sendable (Command) -> CommandResult = { _ in CommandResult() }) {
        self.respond = respond
    }

    package var commands: [Command] { lock.withLock { recorded } }

    package func events(for command: Command) -> AsyncThrowingStream<CommandEvent, any Error> {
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
