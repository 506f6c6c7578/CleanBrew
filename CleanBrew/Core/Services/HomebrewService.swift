import Foundation

package enum HomebrewError: LocalizedError, Equatable, Sendable {
    case notInstalled
    case invalidToken
    case unreadableOutput
    case commandFailed(command: String, status: Int32, message: String)

    package var errorDescription: String? {
        switch self {
        case .notInstalled: "Homebrew est introuvable"
        case .invalidToken: "Nom de paquet Homebrew invalide"
        case .unreadableOutput: "La réponse de Homebrew est illisible"
        case let .commandFailed(command, status, message):
            "brew \(command) a échoué (code \(status))" + (message.isEmpty ? "" : " : \(message)")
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
    case upgradeAll
    case upgrade(BrewPackage)
    case cleanup
    case doctor
    case uninstall(BrewPackage, zap: Bool, force: Bool)
    case service(ServiceOperation, name: String)

    package func arguments(dryRun: Bool) throws(HomebrewError) -> [String] {
        let simulation = dryRun ? ["--dry-run"] : []
        switch self {
        case .update: return ["update"]
        case .upgradeAll: return ["upgrade"] + simulation
        case let .upgrade(package): return ["upgrade"] + simulation + ["--\(package.kind.rawValue)", try Self.checked(package.token)]
        case .cleanup: return ["cleanup", "--prune=all"] + simulation
        case .doctor: return ["doctor"]
        case let .uninstall(package, zap, force):
            let options = (zap && package.kind == .cask ? ["--zap"] : []) + (force ? ["--force"] : [])
            return ["uninstall"] + simulation + ["--\(package.kind.rawValue)"] + options + [try Self.checked(package.token)]
        case let .service(operation, name): return ["services", operation.rawValue, try Self.checked(name)]
        }
    }

    package var supportsDryRun: Bool {
        switch self {
        case .upgradeAll, .upgrade, .cleanup, .uninstall, .doctor: true
        case .update, .service: false
        }
    }

    fileprivate var toleratesFailure: Bool { self == .doctor }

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

    package init(
        executable: URL? = HomebrewService.locateExecutable(),
        runner: any CommandRunning = ProcessRunner(),
        askpass: URL? = nil
    ) {
        self.executable = executable
        self.runner = runner
        self.askpass = askpass
    }

    package static func locateExecutable() -> URL? {
        knownExecutables.first(where: FileManager.default.isExecutableFile).map { URL(filePath: $0) }
    }

    package func inventory() async throws -> BrewInventory {
        try BrewInventoryParser.parse(await output(["info", "--json=v2", "--installed"]))
    }

    package func services() async throws -> [BrewServiceItem] {
        let data = try await output(["services", "list", "--json"])
        guard let services = try? JSONDecoder().decode([BrewServiceItem].self, from: data) else {
            throw HomebrewError.unreadableOutput
        }
        return services
    }

    package func perform(
        _ action: BrewAction,
        dryRun: Bool = false,
        onLine: @Sendable (String) async -> Void
    ) async throws {
        let arguments = try action.arguments(dryRun: dryRun)
        await onLine("$ brew " + arguments.joined(separator: " "))
        if dryRun, !action.supportsDryRun {
            await onLine("Simulation : commande non exécutée")
            return
        }
        let status = try await runner.run(command(arguments), onLine: onLine)
        guard status == 0 || action.toleratesFailure else {
            throw HomebrewError.commandFailed(command: arguments[0], status: status, message: "")
        }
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
