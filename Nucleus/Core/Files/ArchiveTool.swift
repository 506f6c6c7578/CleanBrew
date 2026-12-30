import Foundation

struct ArchiveTool: Sendable {
    struct Output: Sendable {
        let status: Int32
        let text: String
    }

    static let tape = URL(filePath: "/usr/bin/bsdtar")
    static let bundledSevenZip = Bundle.main.bundleURL.appending(path: "Contents/Helpers/7zz")
    static let listingLimit: Duration = .seconds(600)
    static let testLimit: Duration = .seconds(7200)
    private static let sandbox = URL(filePath: "/usr/bin/sandbox-exec")
    private static let environment = ["LC_ALL": "en_US.UTF-8"]
    private static let maximumListing = 512 << 20
    private static let maximumMessages = 1 << 20

    let sevenZip: URL
    let runner: any CommandRunning

    func command(
        _ tool: URL, _ arguments: [String], reading: [URL], listing: Set<URL> = [], writing: URL? = nil, timeout: Duration? = nil, password: String? = nil
    ) throws -> Command {
        guard let toolPath = FileInspector.canonicalPath(tool.path) else { throw ArchiveError.missingTool }
        let readable = try reading.map { url in
            guard let folder = FileInspector.canonicalPath(url.deletingLastPathComponent().path) else {
                throw ArchiveError.unreadable(url.lastPathComponent)
            }
            return folder + "/" + url.lastPathComponent
        }
        let writable = writing.flatMap { FileInspector.canonicalPath($0.path) }
        let listed = listing.compactMap { FileInspector.canonicalPath($0.path) }
        let parameters = [("TOOL", toolPath)] + readable.enumerated().map { ("READ\($0)", $1) } + listed.enumerated().map { ("LIST\($0)", $1) }
            + (writable.map { [("WRITE", $0)] } ?? [])
        return Command(
            executable: Self.sandbox,
            arguments: ["-p", Self.profile(readableCount: readable.count, listedCount: listed.count, isWritable: writable != nil)]
                + parameters.flatMap { ["-D", "\($0)=\($1)"] } + [toolPath] + arguments,
            environment: Self.environment,
            timeout: timeout,
            input: password.map { Data("\($0)\n\($0)\n".utf8) }
        )
    }

    static func profile(readableCount: Int, listedCount: Int, isWritable: Bool) -> String {
        let rules = [
            "(version 1)",
            "(deny default)",
            #"(import "system.sb")"#,
            "(deny network*)",
            "(deny process-fork)",
            #"(allow process-exec (literal (param "TOOL")))"#,
            #"(allow file-read* (literal (param "TOOL")))"#,
            "(allow file-read-metadata)",
        ] + (0 ..< readableCount).map { #"(allow file-read* (subpath (param "READ\#($0)")))"# }
            + (0 ..< listedCount).map { #"(allow file-read* (literal (param "LIST\#($0)")))"# }
        return (rules + (isWritable ? [#"(allow file-read* file-write* (subpath (param "WRITE")))"#] : [])).joined(separator: "\n")
    }

    func list(_ command: Command) async throws -> CommandResult {
        try await runner.run(command, maximumOutput: Self.maximumListing)
    }

    func run(_ command: Command, onOutput: (Data) -> Void = { _ in }, onMessage: (Data) -> Void = { _ in }) async throws -> Output {
        var messages = Data()
        var tail = Data()
        var status: Int32?
        for try await event in runner.events(for: command) {
            switch event {
            case let .output(data):
                onOutput(data)
                tail = (tail + data).suffix(Self.maximumMessages)
            case let .error(data):
                onMessage(data)
                if messages.count < Self.maximumMessages { messages.append(data) }
            case let .exit(code):
                status = code
            }
        }
        guard let status else { throw CancellationError() }
        return Output(status: status, text: String(decoding: messages + Data("\n".utf8) + tail, as: UTF8.self))
    }
}

extension ArchiveTool.Output {
    private static let interruptedStatus: Int32 = 255

    func failure(hasPassword: Bool) -> ArchiveError? {
        guard status != 0 else { return nil }
        if text.localizedCaseInsensitiveContains("wrong password") { return hasPassword ? .wrongPassword : .passwordRequired }
        if status == Self.interruptedStatus || text.contains("Enter password") { return hasPassword ? .wrongPassword : .passwordRequired }
        if text.contains("Missing volume") || text.contains("Unavailable data") { return .missingVolume }
        return text.contains("Cannot open the file as") || text.contains("Unrecognized archive format") ? .unsupported : .damaged
    }
}
