import Foundation

package struct EnvironmentOrigin: Hashable, Sendable {
    package let file: String
    package let line: Int

    package var label: String { "\(file):\(line)" }
}

package struct PathEntry: Identifiable, Hashable, Sendable {
    package enum Status: Hashable, Sendable {
        case valid
        case missing
        case optional
        case notDirectory
        case relative
        case duplicate(of: String)
    }

    package let id: Int
    package let path: String
    package let status: Status
    package let origin: EnvironmentOrigin?
}

package struct EnvironmentVariable: Identifiable, Hashable, Sendable {
    package let name: String
    package let value: String
    package let origin: EnvironmentOrigin?

    package var id: String { name }

    package var displayedValue: String { isSensitive ? "••••••••" : value }

    package var isSensitive: Bool {
        name.firstMatch(of: #/TOKEN|SECRET|PASSW|PASSPHRASE|CREDENTIAL|API_?KEY|ACCESS_?KEY|PRIVATE_?KEY|_KEY$|_AUTH$|_PAT$/#.ignoresCase()) != nil
            || value.firstMatch(of: #/:\/\/[^\/\s:@]*:[^\/\s@]+@/#) != nil
    }
}

package struct EnvironmentReport: Sendable {
    package let shell: String
    package let path: [PathEntry]
    package let variables: [EnvironmentVariable]
}

package enum EnvironmentError: DescribedError, Sendable {
    case unavailable

    package var message: LocalizedStringResource { "Votre terminal n'a pas fourni son environnement" }
}

package struct EnvironmentInspector: Sendable {
    private struct Source {
        let name: String
        let lines: [String]
        let listsPaths: Bool
    }

    private static let marker = "nucleus-environment"
    private static let command = "/bin/echo \(marker); /usr/bin/env -0"
    private static let cryptexFolder = "/var/run/com.apple.security.cryptexd/"
    private static let homebrewVariables: Set<String> = ["HOMEBREW_CELLAR", "HOMEBREW_PREFIX", "HOMEBREW_REPOSITORY"]
    private static let ignoredVariables: Set<String> = ["_", "OLDPWD", "PATH", "PWD", "SHLVL", "TERM"]
    private static let homeFiles = [
        ".zshenv", ".zprofile", ".zshrc", ".zlogin", ".bash_profile", ".bash_login", ".bashrc", ".profile", ".config/fish/config.fish",
    ]

    private let layout: FileSystemLayout
    private let runner: any CommandRunning
    private let shell: URL
    private let timeout: Duration

    package init(
        layout: FileSystemLayout = .system,
        runner: any CommandRunning = SessionRunner(),
        shell: URL = EnvironmentInspector.loginShell(),
        timeout: Duration = .seconds(15)
    ) {
        self.layout = layout
        self.runner = runner
        self.shell = shell
        self.timeout = timeout
    }

    package static func loginShell() -> URL {
        let fallback = URL(filePath: "/bin/zsh")
        guard let account = getpwuid(getuid()), let path = account.pointee.pw_shell.map({ String(cString: $0) }),
              let allowed = try? String(contentsOfFile: "/etc/shells", encoding: .utf8),
              allowed.split(separator: "\n").contains(Substring(path)), FileManager.default.isExecutableFile(atPath: path)
        else { return fallback }
        return URL(filePath: path)
    }

    package func report() async throws -> EnvironmentReport {
        let values = Self.parse(try await output())
        guard let path = values["PATH"] else { throw EnvironmentError.unavailable }
        let sources = sources()
        return EnvironmentReport(
            shell: shell.path,
            path: entries(in: path, sources: sources),
            variables: values.filter { !Self.ignoredVariables.contains($0.key) }
                .map { EnvironmentVariable(name: $0.key, value: $0.value, origin: origin(ofVariable: $0.key, in: sources)) }
                .sorted { $0.name < $1.name }
        )
    }

    static func parse(_ output: Data) -> [String: String] {
        guard let marker = output.range(of: Data("\(marker)\n".utf8), options: .backwards) else { return [:] }
        return output[marker.upperBound...].split(separator: 0).reduce(into: [:]) { values, entry in
            let text = String(decoding: entry, as: UTF8.self)
            guard let separator = text.firstIndex(of: "="), separator != text.startIndex else { return }
            values[String(text[..<separator])] = String(text[text.index(after: separator)...])
        }
    }

    private func output() async throws -> Data {
        let command = Command(executable: shell, arguments: ["-l", "-i", "-c", Self.command], environment: [
            "HOME": layout.home.path, "USER": NSUserName(), "LOGNAME": NSUserName(), "SHELL": shell.path, "TERM": "dumb",
        ])
        return try await withThrowingTaskGroup(of: Data.self) { group in
            group.addTask { try await runner.run(command).output }
            group.addTask {
                try await Task.sleep(for: timeout)
                throw EnvironmentError.unavailable
            }
            defer { group.cancelAll() }
            guard let output = try await group.next() else { throw EnvironmentError.unavailable }
            return output
        }
    }

    private func entries(in path: String, sources: [Source]) -> [PathEntry] {
        var known: [String: String] = [:]
        return path.split(separator: ":", omittingEmptySubsequences: false).enumerated().map { index, component in
            let directory = String(component)
            let canonical = FileInspector.canonicalPath(directory) ?? directory
            defer { if known[canonical] == nil { known[canonical] = directory } }
            return PathEntry(
                id: index,
                path: directory,
                status: status(of: directory, canonical: canonical, known: known),
                origin: origin(ofPath: directory, in: sources)
            )
        }
    }

    private func status(of directory: String, canonical: String, known: [String: String]) -> PathEntry.Status {
        guard directory.hasPrefix("/") else { return .relative }
        if let first = known[canonical] { return .duplicate(of: first) }
        return switch FileInspector.kind(of: canonical) {
        case .directory: .valid
        case nil: directory.hasPrefix(Self.cryptexFolder) ? .optional : .missing
        default: .notDirectory
        }
    }

    private func sources() -> [Source] {
        let etc = layout.root.appending(path: "private/etc")
        let additions = FileInspector.children(of: etc.appending(path: "paths.d")).sorted { $0.path < $1.path }
        let paths = [etc.appending(path: "paths")] + additions
        let shared = ["zshenv", "zprofile", "zshrc", "profile", "bashrc"].map { etc.appending(path: $0) }
        let personal = Self.homeFiles.map { layout.home.appending(path: $0) }
        return (personal + shared).compactMap { source(at: $0, listsPaths: false) } + paths.compactMap { source(at: $0, listsPaths: true) }
    }

    private func source(at url: URL, listsPaths: Bool) -> Source? {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        let isPersonal = FileInspector.isPath(url.path, inside: layout.home.path)
        let name = isPersonal ? "~" + url.path.dropFirst(layout.home.path.count) : url.path.replacing("/private/etc/", with: "/etc/")
        return Source(name: name, lines: text.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }, listsPaths: listsPaths)
    }

    private func origin(ofPath path: String, in sources: [Source]) -> EnvironmentOrigin? {
        guard path.hasPrefix("/") else { return nil }
        let isPersonal = FileInspector.isPath(path, inside: layout.home.path)
        let relative = path.dropFirst(layout.home.path.count)
        let spellings = [path] + (isPersonal ? ["~", "$HOME", "${HOME}"].map { $0 + relative } : [])
        let isHomebrew = path.hasPrefix("/opt/homebrew/")
        return origin(in: sources) { line, source in
            source.listsPaths ? line == path : spellings.contains { Self.mentions($0, in: line) } || isHomebrew && line.contains("brew shellenv")
        }
    }

    private func origin(ofVariable name: String, in sources: [Source]) -> EnvironmentOrigin? {
        origin(in: sources.filter { !$0.listsPaths }) { line, _ in
            let words = line.split { $0.isWhitespace || $0 == ";" }
            let isFishDefinition = words.first == "set" && words.dropFirst().contains(Substring(name))
            return words.contains { $0.hasPrefix(name + "=") } || isFishDefinition
                || Self.homebrewVariables.contains(name) && line.contains("brew shellenv")
        }
    }

    private func origin(in sources: [Source], where matches: (String, Source) -> Bool) -> EnvironmentOrigin? {
        for source in sources {
            if let index = source.lines.firstIndex(where: { !$0.hasPrefix("#") && matches($0, source) }) {
                return EnvironmentOrigin(file: source.name, line: index + 1)
            }
        }
        return nil
    }

    private static func mentions(_ path: String, in line: String) -> Bool {
        line.ranges(of: path).contains { range in
            !line[..<range.lowerBound].hasSuffix("}") && ![line[..<range.lowerBound].last, line[range.upperBound...].first].contains(where: isPathCharacter)
        }
    }

    private static func isPathCharacter(_ character: Character?) -> Bool {
        character.map { $0.isLetter || $0.isNumber || "/._-~".contains($0) } ?? false
    }
}
