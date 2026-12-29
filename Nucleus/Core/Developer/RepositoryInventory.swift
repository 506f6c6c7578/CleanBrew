import Foundation

package struct Repository: Identifiable, Hashable, Sendable {
    package enum Problem: Hashable, Sendable {
        case customCommands
        case unreadable
    }

    package let url: URL
    package var branch: String?
    package var changedFiles = 0
    package var untrackedFiles = 0
    package var unpushedCommits = 0
    package var stashes = 0
    package var hasRemote = false
    package var lastCommit: Date?
    package var problem: Problem?

    package var id: String { url.path }
    package var name: String { url.lastPathComponent }
    package var hasUncommittedWork: Bool { changedFiles + untrackedFiles > 0 }
    package var needsAttention: Bool { hasUncommittedWork || unpushedCommits > 0 || stashes > 0 }
}

package struct RepositoryInventory: Sendable {
    struct Status: Equatable {
        var branch: String?
        var changedFiles = 0
        var untrackedFiles = 0
        var stashes = 0
    }

    private static let maximumDepth = 8
    private static let isolation = ["--no-pager", "--no-optional-locks", "-c", "core.fsmonitor=false"]
    private static let statusArguments = [
        "status", "--porcelain=v2", "--branch", "--show-stash", "--untracked-files=normal", "--ignore-submodules=dirty",
    ]

    private let safety: SafetyGuard
    private let executable: URL?
    private let runner: any CommandRunning

    package init(safety: SafetyGuard, runner: any CommandRunning = ProcessRunner()) {
        self.init(safety: safety, executable: GitRepository.locateExecutable(), runner: runner)
    }

    init(safety: SafetyGuard, executable: URL?, runner: any CommandRunning) {
        self.safety = safety
        self.executable = executable
        self.runner = runner
    }

    package var isGitInstalled: Bool { executable != nil }

    package func scan(progress: WorkProgress? = nil) async -> [Repository] {
        guard executable != nil else { return [] }
        let folders = await safety.projectFolders.concurrentCompactMap { Self.repositories(in: $0, depth: 1) }.flatMap { $0 }
        return await folders.concurrentCompactMap(progress: progress) { url in
            Task.isCancelled ? nil : await repository(at: url)
        }
        .sorted { first, second in
            guard first.needsAttention == second.needsAttention else { return first.needsAttention }
            return (first.lastCommit ?? .distantPast) > (second.lastCommit ?? .distantPast)
        }
    }

    static func parse(_ output: String) -> Status {
        output.split(separator: "\n").reduce(into: Status()) { status, line in
            if line.hasPrefix("# branch.head ") {
                let name = String(line.dropFirst("# branch.head ".count))
                status.branch = name == "(detached)" ? nil : name
            } else if line.hasPrefix("# stash ") {
                status.stashes = Int(line.dropFirst("# stash ".count)) ?? 0
            } else if line.hasPrefix("? ") {
                status.untrackedFiles += 1
            } else if ["1 ", "2 ", "u "].contains(where: line.hasPrefix) {
                status.changedFiles += 1
            }
        }
    }

    static func runsCustomCommands(_ configuration: String) -> Bool {
        configuration.split(separator: "\n").contains { line in
            guard ["local\t", "worktree\t"].contains(where: line.hasPrefix) else { return false }
            return line.lowercased().contains("\tfilter.")
        }
    }

    private static func repositories(in folder: URL, depth: Int) -> [URL] {
        guard !Task.isCancelled else { return [] }
        if FileInspector.exists(folder.appending(path: ".git").path) { return [folder] }
        guard depth < maximumDepth else { return [] }
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey, .isPackageKey, .isVolumeKey]
        let children = (try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles]
        )) ?? []
        return children.filter { child in
            guard let values = try? child.resourceValues(forKeys: keys) else { return false }
            return values.isDirectory == true && values.isSymbolicLink != true && values.isPackage != true && values.isVolume != true
                && ProjectArtifact(rawValue: child.lastPathComponent) == nil
        }
        .flatMap { repositories(in: folder.appending(path: $0.lastPathComponent), depth: depth + 1) }
    }

    private func repository(at url: URL) async -> Repository {
        var repository = Repository(url: url)
        guard let configuration = await git(["config", "--list", "--name-only", "--show-scope"], in: url) else {
            repository.problem = .unreadable
            return repository
        }
        guard !Self.runsCustomCommands(configuration) else {
            repository.problem = .customCommands
            return repository
        }
        guard let output = await git(Self.statusArguments, in: url) else {
            repository.problem = .unreadable
            return repository
        }
        let status = Self.parse(output)
        repository.branch = status.branch
        repository.changedFiles = status.changedFiles
        repository.untrackedFiles = status.untrackedFiles
        repository.stashes = status.stashes
        repository.hasRemote = await git(["remote"], in: url)?.isEmpty == false
        repository.unpushedCommits = await number(["rev-list", "--count", "--branches", "--not", "--remotes"], in: url) ?? 0
        repository.lastCommit = await number(["log", "-1", "--no-show-signature", "--format=%ct"], in: url).map { Date(timeIntervalSince1970: TimeInterval($0)) }
        return repository
    }

    private func number(_ arguments: [String], in url: URL) async -> Int? {
        await git(arguments, in: url).flatMap { Int($0.trimmingCharacters(in: .whitespacesAndNewlines)) }
    }

    private func git(_ arguments: [String], in url: URL) async -> String? {
        guard let executable else { return nil }
        let command = Command(
            executable: executable,
            arguments: Self.isolation + ["-C", url.path] + arguments,
            environment: ["HOME": safety.layout.home.path, "GIT_TERMINAL_PROMPT": "0", "GIT_NO_LAZY_FETCH": "1"],
            timeout: .seconds(60)
        )
        guard let result = try? await runner.run(command), result.status == 0 else { return nil }
        return result.outputText
    }
}
