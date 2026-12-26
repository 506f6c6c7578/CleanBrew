import Foundation

package struct ProjectArtifactInventory: Sendable {
    private struct Finding: Sendable {
        let artifact: ProjectArtifact
        let url: URL
        let lastActivity: Date?
    }

    private struct Survey: Sendable {
        var findings: [Finding] = []
        var lastActivity: Date?

        mutating func recordActivity(_ date: Date?) {
            lastActivity = [lastActivity, date].compactMap { $0 }.max()
        }
    }

    private static let maximumDepth = 10
    private static let protectedFolders = ["Desktop", "Documents", "Downloads"]
    private static let keys: Set<URLResourceKey> = [
        .isDirectoryKey, .isSymbolicLinkKey, .isPackageKey, .isVolumeKey, .contentModificationDateKey,
    ]

    private let safety: SafetyGuard
    private let git: GitRepository

    package init(safety: SafetyGuard, runner: any CommandRunning = ProcessRunner()) {
        self.init(safety: safety, gitExecutable: GitRepository.locateExecutable(), runner: runner)
    }

    init(safety: SafetyGuard, gitExecutable: URL?, runner: any CommandRunning) {
        self.safety = safety
        git = GitRepository(home: safety.layout.home, executable: gitExecutable, runner: runner)
    }

    package func scan() async -> [ProjectArtifactItem] {
        let folders = FileInspector.children(of: safety.layout.home).filter {
            SafetyGuard.mayHoldProjects(homeFolder: $0.lastPathComponent) && FileInspector.kind(of: $0.path) == .directory
        }
        let findings = await folders.concurrentCompactMap { Self.survey($0, depth: 1).findings }.flatMap { $0 }
        return await findings.concurrentCompactMap { finding in
            guard let file = try? safety.cleanableFile(at: finding.url, scope: .projectArtifact),
                  await !git.mayTrack(finding.url),
                  let size = FileInspector.size(of: finding.url), size > 0
            else { return nil }
            return ProjectArtifactItem(artifact: finding.artifact, file: file, lastActivity: finding.lastActivity, size: size)
        }
        .sorted { $0.size > $1.size }
    }

    package func trackedFiles(among files: [CleanableFile]) async -> Set<CleanableFile> {
        Set(await files.concurrentCompactMap { await git.mayTrack($0.url) ? $0 : nil })
    }

    package func unreadableFolders() -> [String] {
        Self.protectedFolders.filter { name in
            let path = safety.layout.home.appending(path: name).path
            return FileInspector.kind(of: path) == .directory
                && (try? FileManager.default.contentsOfDirectory(atPath: path)) == nil
        }
    }

    private static func survey(_ directory: URL, depth: Int) -> Survey {
        var survey = Survey()
        guard depth <= maximumDepth, !Task.isCancelled else { return survey }
        let children = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: Array(keys))) ?? []
        var artifacts: [ProjectArtifact] = []
        for child in children {
            guard let values = try? child.resourceValues(forKeys: keys), values.isSymbolicLink != true else { continue }
            let name = child.lastPathComponent
            guard values.isDirectory == true else {
                if !name.hasPrefix(".") { survey.recordActivity(values.contentModificationDate) }
                continue
            }
            if let artifact = ProjectArtifact(rawValue: name) {
                if artifact.isRegenerable(in: directory) { artifacts.append(artifact) }
                continue
            }
            guard !name.hasPrefix("."), values.isPackage != true, values.isVolume != true else { continue }
            let nested = Self.survey(directory.appending(path: name), depth: depth + 1)
            survey.findings += nested.findings
            survey.recordActivity(nested.lastActivity)
        }
        survey.findings += artifacts.map {
            Finding(artifact: $0, url: directory.appending(path: $0.rawValue), lastActivity: survey.lastActivity)
        }
        return survey
    }
}
