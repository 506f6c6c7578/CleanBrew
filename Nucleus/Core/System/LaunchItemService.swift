import Foundation

package enum LaunchItemError: DescribedError, Sendable {
    case invalidLabel
    case commandFailed(String)

    package var message: LocalizedStringResource {
        switch self {
        case .invalidLabel: "Identifiant launchd invalide"
        case let .commandFailed(message): "launchctl a échoué : \(message)"
        }
    }
}

package struct LaunchItemService: Sendable {
    private static let launchctl = URL(filePath: "/bin/launchctl")
    private static let unloadAttempts = 30

    private let runner: any CommandRunning
    private let administrator: AdministratorRunner
    private let userDomain = "gui/\(getuid())"

    package init(runner: any CommandRunning = ProcessRunner()) {
        self.runner = runner
        administrator = AdministratorRunner(runner: runner)
    }

    package static func directories(in layout: FileSystemLayout) -> [ScanDirectory] {
        layout.scanDirectories.filter(\.location.holdsLaunchItems)
    }

    package func items(safety: SafetyGuard, index: OwnershipIndex) async -> [LaunchItem] {
        async let disabledInUserDomain = disabledLabels(in: userDomain)
        async let disabledInSystem = disabledLabels(in: "system")
        async let loadedInUserDomain = loadedLabels()
        let (userDisabled, systemDisabled, userLoaded) = await (disabledInUserDomain, disabledInSystem, loadedInUserDomain)

        let reader = LibraryReader(layout: safety.layout, hasFullDiskAccess: false)
        let entries = Self.directories(in: safety.layout).flatMap(reader.entries)
        return await entries.concurrentCompactMap { entry in
            guard let launch = entry.launch, Self.isValid(launch.label),
                  let file = try? safety.cleanableFile(at: entry.url, scope: .libraryEntry)
            else { return nil }
            let domain = Self.domain(of: entry.directory)
            let isDaemon = domain == .daemon
            return LaunchItem(
                file: file,
                label: launch.label,
                domain: domain,
                program: launch.program,
                isProgramMissing: launch.isProgramMissing,
                ownerName: index.owner(of: entry.name, in: entry.directory, launch: launch)?.displayName,
                isEnabled: !(isDaemon ? systemDisabled : userDisabled).contains(launch.label),
                isLoaded: isDaemon ? await isDaemonLoaded(launch.label) : userLoaded.contains(launch.label),
                arguments: launch.arguments,
                signature: launch.programSignature
            )
        }
        .sorted { $0.label.localizedCaseInsensitiveCompare($1.label) == .orderedAscending }
    }

    package func setEnabled(_ isEnabled: Bool, for item: LaunchItem) async throws {
        let isDaemon = item.domain == .daemon
        let target = try serviceTarget(label: item.label, isDaemon: isDaemon)
        let domain = isDaemon ? "system" : userDomain
        let commands = isEnabled
            ? [["enable", target]] + (item.isLoaded ? [] : [["bootstrap", domain, item.file.url.path]])
            : [["disable", target]] + (item.isLoaded ? [["bootout", target]] : [])
        try await launchctl(commands, asAdministrator: isDaemon)
    }

    func reloadAgent(at url: URL) async throws {
        guard let launch = LaunchDefinition(url: url), await loadedLabels().contains(launch.label) else { return }
        let target = try serviceTarget(label: launch.label, isDaemon: false)
        try await launchctl([["bootout", target]], asAdministrator: false)
        for _ in 0 ..< Self.unloadAttempts where await loadedLabels().contains(launch.label) {
            try await Task.sleep(for: .milliseconds(100))
        }
        try await launchctl([["bootstrap", userDomain, url.path]], asAdministrator: false)
    }

    package func unload(_ files: [CleanableFile], layout: FileSystemLayout) async -> [CleaningOutcome] {
        let services = files.compactMap { file in launchService(of: file, layout: layout).map { (file, $0.label, $0.isDaemon) } }
        guard !services.isEmpty else { return [] }
        let loadedLabels = await loadedLabels()
        var failures: [CleaningOutcome] = []
        var daemons: [(url: URL, target: String)] = []
        for (file, label, isDaemon) in services {
            do {
                let target = try serviceTarget(label: label, isDaemon: isDaemon)
                if isDaemon {
                    if await isDaemonLoaded(label) { daemons.append((file.url, target)) }
                } else if loadedLabels.contains(label) {
                    try await launchctl([["bootout", target]], asAdministrator: false)
                }
            } catch {
                failures.append(CleaningOutcome(url: file.url, result: .failed(error.localizedDescription)))
            }
        }
        do {
            try await launchctl(daemons.map { ["bootout", $0.target] }, asAdministrator: true)
        } catch {
            failures += daemons.map { CleaningOutcome(url: $0.url, result: .failed(error.localizedDescription)) }
        }
        return failures
    }

    static func parseDisabledLabels(_ output: String) -> Set<String> {
        Set(output.split(separator: "\n").compactMap { line in
            guard let match = line.firstMatch(of: #/"([^"]+)"\s*=>\s*(disabled|true)\b/#) else { return nil }
            return String(match.1)
        })
    }

    static func parseLoadedLabels(_ output: String) -> Set<String> {
        Set(output.split(separator: "\n").dropFirst().compactMap { line in
            let columns = line.split(separator: "\t")
            return columns.count == 3 ? String(columns[2]) : nil
        })
    }

    private static func isValid(_ label: String) -> Bool {
        label.wholeMatch(of: #/[A-Za-z0-9][A-Za-z0-9._\-]*/#) != nil
    }

    private static func domain(of directory: ScanDirectory) -> LaunchItem.Domain {
        guard directory.isShared else { return .userAgent }
        return directory.location == .launchDaemons ? .daemon : .sharedAgent
    }

    private func serviceTarget(label: String, isDaemon: Bool) throws -> String {
        guard Self.isValid(label), !LibraryEntryName(label).isApple else { throw LaunchItemError.invalidLabel }
        return (isDaemon ? "system/" : userDomain + "/") + label
    }

    private func launchService(of file: CleanableFile, layout: FileSystemLayout) -> (label: String, isDaemon: Bool)? {
        let parent = file.url.deletingLastPathComponent().path
        guard let directory = layout.scanDirectories.first(where: { $0.url.path == parent }),
              directory.location.holdsLaunchItems,
              let launch = LaunchDefinition(url: file.url)
        else { return nil }
        return (launch.label, Self.domain(of: directory) == .daemon)
    }

    private func launchctl(_ commands: [[String]], asAdministrator: Bool) async throws {
        guard !commands.isEmpty else { return }
        if asAdministrator {
            try await administrator.run(
                commands.map { [Self.launchctl.path] + $0 },
                sequence: .stopAtFirstFailure,
                prompt: "Nucleus veut modifier un service système."
            )
            return
        }
        for arguments in commands {
            let result = try await runner.run(Command(executable: Self.launchctl, arguments: arguments))
            guard result.status == 0 else {
                throw LaunchItemError.commandFailed(result.errorText.trimmingCharacters(in: .whitespacesAndNewlines))
            }
        }
    }

    private func disabledLabels(in domain: String) async -> Set<String> {
        Self.parseDisabledLabels(await output(["print-disabled", domain]) ?? "")
    }

    private func loadedLabels() async -> Set<String> {
        Self.parseLoadedLabels(await output(["list"]) ?? "")
    }

    private func isDaemonLoaded(_ label: String) async -> Bool {
        await output(["print", "system/" + label]) != nil
    }

    private func output(_ arguments: [String]) async -> String? {
        guard let result = try? await runner.run(Command(executable: Self.launchctl, arguments: arguments, timeout: .seconds(20))),
              result.status == 0
        else { return nil }
        return result.outputText
    }
}
