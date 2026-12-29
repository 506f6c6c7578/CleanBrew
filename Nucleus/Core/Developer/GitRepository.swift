import Foundation

struct GitRepository: Sendable {
    private static let knownExecutables = [
        "/Library/Developer/CommandLineTools/usr/bin/git",
        "/Applications/Xcode.app/Contents/Developer/usr/bin/git",
        "/opt/homebrew/bin/git",
        "/usr/local/bin/git",
    ]

    let home: URL
    let executable: URL?
    let runner: any CommandRunning

    static func locateExecutable() -> URL? {
        knownExecutables.first(where: FileManager.default.isExecutableFile).map { URL(filePath: $0) }
    }

    func mayTrack(_ url: URL) async -> Bool {
        let project = url.deletingLastPathComponent()
        guard Self.contains(project, home: home) else { return false }
        guard let executable else { return true }
        let arguments = [
            "-c", "core.fsmonitor=false", "-C", project.path, "ls-files", "-z", "--", url.lastPathComponent,
        ]
        guard let result = try? await runner.run(Command(executable: executable, arguments: arguments, timeout: .seconds(60))), result.status == 0
        else { return true }
        return !result.output.isEmpty
    }

    static func contains(_ folder: URL, home: URL) -> Bool {
        var directory = folder
        while FileInspector.isPath(directory.path, inside: home.path) {
            if FileInspector.exists(directory.appending(path: ".git").path) { return true }
            directory.deleteLastPathComponent()
        }
        return FileInspector.exists(home.appending(path: ".git").path)
    }
}
