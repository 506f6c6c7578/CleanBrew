import Foundation
import NucleusCore

enum InvocationError: DescribedError {
    case unknownCommand(String)
    case unknownOption(String)
    case missingName
    case unknownApplication(String)
    case ambiguousApplication(String, [String])
    case confirmationRequired
    case missingFolder
    case missingFile
    case unknownContainer(String)
    case missingContainerEngine
    case missingGit
    case invalidProcess
    case unknownHost(String)
    case unknownLaunchItem(String)
    case invalidHostsArguments
    case missingArchive
    case unknownArchiveFormat(String)
    case passwordUnsupported
    case differentPasswords

    var message: LocalizedStringResource {
        switch self {
        case let .unknownCommand(name): "commande inconnue : \(name)"
        case let .unknownOption(name): "option inconnue : \(name)"
        case .missingName: "indiquez le nom ou l'identifiant d'une application"
        case let .unknownApplication(name): "application introuvable : \(name)"
        case let .ambiguousApplication(name, identifiers):
            "plusieurs applications s'appellent \(name), indiquez un identifiant : \(identifiers.joined(separator: ", "))"
        case .missingFolder: "indiquez un dossier"
        case .missingFile: "indiquez au moins un fichier"
        case let .unknownContainer(name): "conteneur introuvable : \(name)"
        case .missingContainerEngine: "Docker et Podman sont introuvables"
        case .missingGit: "Git est introuvable"
        case .invalidProcess: "indiquez le PID d'un processus ouvert"
        case let .unknownHost(name): "aucun nom ni profil modifiable : \(name)"
        case let .unknownLaunchItem(name): "agent ou démon introuvable : \(name)"
        case .invalidHostsArguments: "utilisez hosts, hosts enable <nom> ou hosts disable <nom>"
        case .missingArchive: "indiquez une archive"
        case let .unknownArchiveFormat(name): "format d'archive inconnu : \(name). Utilisez zip, 7z, tar, tar.gz, tar.bz2 ou tar.xz"
        case .passwordUnsupported: "seuls les formats zip et 7z acceptent un mot de passe"
        case .differentPasswords: "les deux mots de passe sont différents"
        case .confirmationRequired: "sans terminal interactif, ajoutez --yes pour confirmer ou --dry-run pour simuler"
        }
    }
}

struct Invocation {
    let command: CommandLineCommand
    let operands: [String]
    let isJSON: Bool
    let isDryRun: Bool
    let isConfirmed: Bool
    let asksPassword: Bool

    init(_ arguments: [String]) throws {
        let text = arguments.first ?? CommandLineCommand.help.rawValue
        guard let command = ["--help", "-h"].contains(text) ? .help : CommandLineCommand(rawValue: text) else {
            throw InvocationError.unknownCommand(text)
        }
        let options = Set(arguments.dropFirst().filter { $0.hasPrefix("-") })
        let known = Set(command.options.map(\.rawValue))
        if let unknown = options.subtracting(known).first { throw InvocationError.unknownOption(unknown) }
        self.command = command
        operands = arguments.dropFirst().filter { !$0.hasPrefix("-") }
        isJSON = options.contains(CommandLineOption.json.rawValue)
        isDryRun = options.contains(CommandLineOption.simulation.rawValue)
        isConfirmed = options.contains(CommandLineOption.confirmation.rawValue)
        asksPassword = options.contains(CommandLineOption.password.rawValue)
    }

    var output: Output { Output(isJSON: isJSON) }
    var name: String { operands.joined(separator: " ") }
}
