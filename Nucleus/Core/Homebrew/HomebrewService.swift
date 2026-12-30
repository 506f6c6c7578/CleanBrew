import Foundation

package enum HomebrewError: DescribedError, Equatable, Sendable {
    case notInstalled
    case invalidToken
    case unreadableOutput
    case commandFailed(command: String, status: Int32, message: String)

    package var message: LocalizedStringResource {
        switch self {
        case .notInstalled: "Homebrew est introuvable"
        case .invalidToken: "Nom de paquet Homebrew invalide"
        case .unreadableOutput: "La réponse de Homebrew est illisible"
        case let .commandFailed(command, status, message) where message.isEmpty: "brew \(command) a échoué (code \(status))"
        case let .commandFailed(command, status, message): "brew \(command) a échoué (code \(status)) : \(message)"
        }
    }
}

package enum BrewAction: Hashable, Sendable {
    package enum ServiceOperation: String, Sendable {
        case start
        case stop
        case restart
    }

    case update
    case install(BrewPackage.Kind, token: String)
    case upgradeAll
    case upgrade(BrewPackage)
    case cleanup
    case doctor
    case uninstall(BrewPackage, zap: Bool, force: Bool)
    case service(ServiceOperation, name: String)
    case tap(String)
    case untap(String)
    case installBundle(URL)

    package func arguments(dryRun: Bool) throws(HomebrewError) -> [String] {
        let simulation = dryRun ? ["--dry-run"] : []
        switch self {
        case .update: return ["update"]
        case let .install(kind, token): return ["install"] + simulation + ["--\(kind.rawValue)", try Self.checked(token)]
        case .upgradeAll: return ["upgrade"] + simulation
        case let .upgrade(package): return ["upgrade"] + simulation + ["--\(package.kind.rawValue)", try Self.checked(package.token)]
        case .cleanup: return ["cleanup", "--prune=all"] + simulation
        case .doctor: return ["doctor"]
        case let .uninstall(package, zap, force):
            let options = (zap && package.kind == .cask ? ["--zap"] : []) + (force ? ["--force"] : [])
            return ["uninstall"] + simulation + ["--\(package.kind.rawValue)"] + options + [try Self.checked(package.token)]
        case let .service(operation, name): return ["services", operation.rawValue, try Self.checked(name)]
        case let .tap(name): return ["tap", try Self.checkedTap(name)]
        case let .untap(name): return ["untap", try Self.checkedTap(name)]
        case let .installBundle(file): return ["bundle", "install", "--no-upgrade", "--file=\(file.path)"]
        }
    }

    package var supportsDryRun: Bool {
        switch self {
        case .install, .upgradeAll, .upgrade, .cleanup, .uninstall, .doctor: true
        case .update, .service, .tap, .untap, .installBundle: false
        }
    }

    package var isService: Bool {
        if case .service = self { true } else { false }
    }

    fileprivate var toleratesFailure: Bool { self == .doctor }

    package static func isValidTap(_ name: String) -> Bool {
        (try? checkedTap(name)) != nil
    }

    private static func checkedTap(_ name: String) throws(HomebrewError) -> String {
        guard name.split(separator: "/", omittingEmptySubsequences: false).count == 2 else { throw .invalidToken }
        return try checked(name)
    }

    private static func checked(_ token: String) throws(HomebrewError) -> String {
        guard token.wholeMatch(of: #/[A-Za-z0-9][A-Za-z0-9+_.@\-]*(\/[A-Za-z0-9][A-Za-z0-9+_.@\-]*){0,2}/#) != nil else {
            throw .invalidToken
        }
        return token
    }
}

package actor HomebrewService {
    private static let knownExecutables = ["/opt/homebrew/bin/brew", "/usr/local/bin/brew"]
    private static let forwardedVariables = ["HOME", "USER", "LOGNAME", "TMPDIR", "http_proxy", "https_proxy", "all_proxy", "no_proxy"]

    package nonisolated let executable: URL?
    private let runner: any CommandRunning
    private let askpass: URL?
    private let cache: URL

    package init(
        executable: URL? = HomebrewService.locateExecutable(),
        runner: any CommandRunning = ProcessRunner(),
        askpass: URL? = HomebrewService.locateAskpass(),
        cache: URL = FileSystemLayout.system.userLibrary.appending(path: "Caches/Homebrew")
    ) {
        self.executable = executable
        self.runner = runner
        self.askpass = askpass
        self.cache = cache
    }

    package static func locateExecutable() -> URL? {
        knownExecutables.first(where: FileManager.default.isExecutableFile).map { URL(filePath: $0) }
    }

    package static func locateAskpass(in bundle: Bundle = .main) -> URL? {
        bundle.preferredLocalizations.first.flatMap { bundle.url(forResource: "askpass-\($0)", withExtension: "sh") }
    }

    package func inventory() async throws -> BrewInventory {
        try BrewInventoryParser.parse(await output(["info", "--json=v2", "--installed"]))
    }

    package func lastUpdate() -> Date? {
        guard executable != nil else { return nil }
        let folder = cache.appending(path: "api")
        return [folder, folder.appending(path: "internal")]
            .flatMap { (try? FileManager.default.contentsOfDirectory(at: $0, includingPropertiesForKeys: [.contentModificationDateKey])) ?? [] }
            .filter { $0.lastPathComponent.hasSuffix(".jws.json") }
            .compactMap { try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate }
            .max()
    }

    package func services() async throws -> [BrewServiceItem] {
        try await decoded(["services", "list", "--json"])
    }

    package func taps() async throws -> [BrewTap] {
        try await decoded(["tap-info", "--installed", "--json"])
    }

    package func dependencies() async throws -> DependencyGraph {
        DependencyGraph(parsing: String(decoding: try await output(["deps", "--installed", "--direct"]), as: UTF8.self))
    }

    package func exportBundle() async throws -> Data {
        try await output(["bundle", "dump", "--file=-"])
    }

    package func perform(
        _ action: BrewAction,
        dryRun: Bool = false,
        onLine: @Sendable (String) async -> Void
    ) async throws {
        let arguments = try action.arguments(dryRun: dryRun)
        await onLine("$ brew " + arguments.joined(separator: " "))
        if dryRun, !action.supportsDryRun {
            await onLine(String(localized: "Simulation : commande non exécutée"))
            return
        }
        let status = try await runner.run(command(arguments), onLine: onLine)
        guard status == 0 || action.toleratesFailure else {
            throw HomebrewError.commandFailed(command: arguments[0], status: status, message: "")
        }
    }

    package func install(_ brewfile: Brewfile, dryRun: Bool, onLine: @Sendable (String) async -> Void) async throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "Nucleus-\(UUID().uuidString).Brewfile")
        try Data(brewfile.contents.utf8).write(to: file, options: .withoutOverwriting)
        defer { try? FileManager.default.removeItem(at: file) }
        try await perform(.installBundle(file), dryRun: dryRun, onLine: onLine)
    }

    private func decoded<Value: Decodable>(_ arguments: [String]) async throws -> Value {
        let data = try await output(arguments)
        guard let value = try? JSONDecoder().decode(Value.self, from: data) else {
            throw HomebrewError.unreadableOutput
        }
        return value
    }

    private func output(_ arguments: [String]) async throws -> Data {
        let result = try await runner.run(command(arguments))
        guard result.status == 0 else {
            let message = result.errorText.split(separator: "\n").last.map(String.init) ?? ""
            throw HomebrewError.commandFailed(command: arguments[0], status: result.status, message: message)
        }
        return result.output
    }

    private func command(_ arguments: [String]) throws(HomebrewError) -> Command {
        guard let executable else { throw .notInstalled }
        var environment = ProcessInfo.processInfo.environment.filter { Self.forwardedVariables.contains($0.key) }
        environment["PATH"] = executable.deletingLastPathComponent().path + ":/usr/bin:/bin:/usr/sbin:/sbin"
        environment["LANG"] = "en_US.UTF-8"
        environment["SUDO_ASKPASS"] = askpass?.path
        for flag in ["HOMEBREW_NO_COLOR", "HOMEBREW_NO_ENV_HINTS", "HOMEBREW_NO_ASK", "HOMEBREW_NO_AUTO_UPDATE"] {
            environment[flag] = "1"
        }
        return Command(executable: executable, arguments: arguments, environment: environment)
    }
}
