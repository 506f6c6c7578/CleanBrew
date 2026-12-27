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
    package let origins: [EnvironmentOrigin]
    package let removal: PathRemoval?

    package var originLabel: String? { origins.isEmpty ? nil : origins.map(\.label).joined(separator: ", ") }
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
        enum Role {
            case startup
            case paths
            case other
        }

        let url: URL
        let name: String
        let lines: [String]
        let role: Role
    }

    private struct Mention {
        enum Placement {
            case prepended
            case listed
            case appended
        }

        let origin: EnvironmentOrigin
        let file: URL
        let line: String
        let placement: Placement?
    }

    private static let marker = "nucleus-environment"
    private static let command = "/bin/echo \(marker); /usr/bin/env -0"
    private static let systemFolders = ["/var/run/com.apple.security.cryptexd/", "/pkg/env/"]
    private static let homebrewFolders: Set<String> = ["/opt/homebrew/bin", "/opt/homebrew/sbin"]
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
        let directories = path.split(separator: ":", omittingEmptySubsequences: false).map(String.init)
        let counts = Dictionary(directories.map { ($0, 1) }, uniquingKeysWith: +)
        let mentions = Dictionary(uniqueKeysWithValues: counts.map { ($0.key, self.mentions(of: $0.key, count: $0.value, in: sources)) })
        var known: [String: String] = [:]
        var seen: [String: Int] = [:]
        return directories.enumerated().map { index, directory in
            let canonical = FileInspector.canonicalPath(directory) ?? directory
            let status = status(of: directory, canonical: canonical, known: known)
            let position = seen[directory, default: 0]
            seen[directory] = position + 1
            if known[canonical] == nil { known[canonical] = directory }
            let found = mentions[directory] ?? []
            let exact = found.count == counts[directory] && found.allSatisfy { $0.placement != nil } ? found[position] : nil
            return PathEntry(
                id: index,
                path: directory,
                status: status,
                origins: exact.map { [$0.origin] } ?? found.map(\.origin),
                removal: exact.flatMap { removal(of: directory, status: status, $0) }
            )
        }
    }

    private func removal(of directory: String, status: PathEntry.Status, _ mention: Mention) -> PathRemoval? {
        switch status {
        case .duplicate: break
        case .missing where !directory.hasPrefix("/Volumes/"): break
        default: return nil
        }
        let removal = PathRemoval(file: mention.file, line: mention.origin.line, text: mention.line)
        guard ShellProfile.adds(onlyOneOf: spellings(of: directory), mention.line), ShellProfile.isEditable(mention.file, in: layout),
              let text = try? String(contentsOf: mention.file, encoding: .utf8), ShellProfile(text: text).removing(removal) != nil
        else { return nil }
        return removal
    }

    private func status(of directory: String, canonical: String, known: [String: String]) -> PathEntry.Status {
        guard directory.hasPrefix("/") else { return .relative }
        if let first = known[canonical] { return .duplicate(of: first) }
        return switch FileInspector.kind(of: canonical) {
        case .directory: .valid
        case nil: Self.systemFolders.contains(where: directory.hasPrefix) ? .optional : .missing
        default: .notDirectory
        }
    }

    private func sources() -> [Source] {
        let etc = layout.root.appending(path: "private/etc")
        let additions = FileInspector.children(of: etc.appending(path: "paths.d")).sorted { $0.path < $1.path }
        let paths = [etc.appending(path: "paths")] + additions
        let shared = ["zshenv", "zprofile", "zshrc", "profile", "bashrc"].map { etc.appending(path: $0) }
        let personal = Self.homeFiles.map { layout.home.appending(path: $0) }
        let startup = startupFiles()
        return (personal + shared).compactMap { source(at: $0, startup.contains($0.lastPathComponent) ? .startup : .other) }
            + paths.compactMap { source(at: $0, .paths) }
    }

    private func startupFiles() -> Set<String> {
        switch shell.lastPathComponent {
        case "zsh": [".zprofile", ".zshrc", ".zlogin"]
        case "bash": Set([".bash_profile", ".bash_login", ".profile"].first { FileInspector.exists(layout.home.appending(path: $0).path) }.map { [$0] } ?? [])
        default: []
        }
    }

    private func source(at url: URL, _ role: Source.Role) -> Source? {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        let isPersonal = FileInspector.isPath(url.path, inside: layout.home.path)
        let name = isPersonal ? "~" + url.path.dropFirst(layout.home.path.count) : url.path.replacing("/private/etc/", with: "/etc/")
        return Source(url: url, name: name, lines: text.components(separatedBy: "\n"), role: role)
    }

    private func spellings(of path: String) -> [String] {
        guard FileInspector.isPath(path, inside: layout.home.path) else { return [path] }
        return [path] + ["~", "$HOME", "${HOME}"].map { $0 + path.dropFirst(layout.home.path.count) }
    }

    private func mentions(of path: String, count: Int, in sources: [Source]) -> [Mention] {
        guard path.hasPrefix("/") else { return [] }
        let spellings = spellings(of: path)
        let mentions = sources.flatMap { source in
            source.lines.enumerated().compactMap { index, line in
                mention(of: path, spellings, in: line, EnvironmentOrigin(file: source.name, line: index + 1), source)
            }
        }
        let placed = mentions.filter { $0.placement != nil }
        return placed.count == count ? Self.inPathOrder(placed) : mentions
    }

    private func mention(
        of path: String, _ spellings: [String], in line: String, _ origin: EnvironmentOrigin, _ source: Source
    ) -> Mention? {
        let content = line.trimmingCharacters(in: .whitespaces)
        let placement: Mention.Placement?
        if source.role == .paths {
            guard content == path else { return nil }
            placement = .listed
        } else if content.hasPrefix("#") {
            return nil
        } else if Self.homebrewFolders.contains(path), content.contains("brew shellenv") {
            placement = .prepended
        } else if let range = spellings.lazy.compactMap({ Self.range(of: $0, in: content) }).first {
            placement = Self.placement(of: range, in: content)
        } else {
            return nil
        }
        return Mention(origin: origin, file: source.url, line: line, placement: source.role == .other ? nil : placement)
    }

    private static func placement(of directory: Range<String.Index>, in line: String) -> Mention.Placement? {
        if line.contains("path+=(") { return .appended }
        guard line.firstMatch(of: #/(?:^|[\s;])(?:PATH=|path=\()/#) != nil, let current = line.firstRange(of: #/\$\{?(?:PATH|path)\b/#) else { return nil }
        return current.lowerBound < directory.lowerBound ? .appended : .prepended
    }

    private static func inPathOrder(_ mentions: [Mention]) -> [Mention] {
        mentions.filter { $0.placement == .prepended }.reversed()
            + mentions.filter { $0.placement == .listed }
            + mentions.filter { $0.placement == .appended }
    }

    private func origin(ofVariable name: String, in sources: [Source]) -> EnvironmentOrigin? {
        for source in sources where source.role != .paths {
            let index = source.lines.firstIndex { line in
                let words = line.split { $0.isWhitespace || $0 == ";" }
                guard let first = words.first, !first.hasPrefix("#") else { return false }
                return words.contains { $0.hasPrefix(name + "=") } || first == "set" && words.dropFirst().contains(Substring(name))
                    || Self.homebrewVariables.contains(name) && line.contains("brew shellenv")
            }
            if let index { return EnvironmentOrigin(file: source.name, line: index + 1) }
        }
        return nil
    }

    private static func range(of path: String, in line: String) -> Range<String.Index>? {
        line.ranges(of: path).first { range in
            !line[..<range.lowerBound].hasSuffix("}") && ![line[..<range.lowerBound].last, line[range.upperBound...].first].contains(where: isPathCharacter)
        }
    }

    private static func isPathCharacter(_ character: Character?) -> Bool {
        character.map { $0.isLetter || $0.isNumber || "/._-~".contains($0) } ?? false
    }
}
