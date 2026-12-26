import Foundation

enum InvocationError: LocalizedError {
    case unknownCommand(String)
    case unknownOption(String)
    case missingName
    case unknownApplication(String)
    case ambiguousApplication(String, [String])
    case confirmationRequired

    var errorDescription: String? {
        switch self {
        case let .unknownCommand(name): "commande inconnue : \(name)"
        case let .unknownOption(name): "option inconnue : \(name)"
        case .missingName: "indiquez le nom ou l'identifiant d'une application"
        case let .unknownApplication(name): "application introuvable : \(name)"
        case let .ambiguousApplication(name, identifiers):
            "plusieurs applications s'appellent \(name), indiquez un identifiant : \(identifiers.joined(separator: ", "))"
        case .confirmationRequired: "sans terminal interactif, ajoutez --yes pour confirmer ou --dry-run pour simuler"
        }
    }
}

struct Invocation {
    enum Command: String {
        case status, clean, uninstall, apps, scan, orphans, brew, launch, projects, ports, help

        var isDestructive: Bool { self == .clean || self == .uninstall }
    }

    let command: Command
    let name: String
    let isDryRun: Bool
    let isConfirmed: Bool

    init(_ arguments: [String]) throws {
        let text = arguments.first ?? Command.help.rawValue
        guard let command = ["--help", "-h"].contains(text) ? .help : Command(rawValue: text) else {
            throw InvocationError.unknownCommand(text)
        }
        let options = Set(arguments.dropFirst().filter { $0.hasPrefix("-") })
        let known: Set<String> = command.isDestructive ? ["--dry-run", "--yes"] : []
        if let unknown = options.subtracting(known).first { throw InvocationError.unknownOption(unknown) }
        self.command = command
        name = arguments.dropFirst().filter { !$0.hasPrefix("-") }.joined(separator: " ")
        isDryRun = options.contains("--dry-run")
        isConfirmed = options.contains("--yes")
    }
}
