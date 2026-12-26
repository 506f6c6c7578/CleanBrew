import Foundation
import NucleusCore

@main
struct NucleusCLI {
    private static let usage = """
    Usage : nucleus-cli <commande>

      apps             Liste les applications et leur source
      scan <nom>       Analyse les résidus d'une application
      orphans          Liste les dossiers orphelins
      brew             Résume l'inventaire Homebrew
      launch           Liste les agents et démons
      projects         Liste les dépendances de projets recréables
      ports            Liste les ports en écoute et leur processus

    Toutes les commandes sont en lecture seule.
    """

    static func main() async {
        do {
            try await run(Array(CommandLine.arguments.dropFirst()))
        } catch {
            FileHandle.standardError.write(Data("Erreur : \(error.localizedDescription)\n".utf8))
            exit(1)
        }
    }

    private static func run(_ arguments: [String]) async throws {
        guard let command = arguments.first, ["apps", "scan", "orphans", "brew", "launch", "projects", "ports"].contains(command) else {
            print(usage)
            return
        }
        if command == "projects" {
            await printProjects()
            return
        }
        if command == "ports" {
            try await printPorts()
            return
        }
        let brew = HomebrewService()
        let inventory = brew.executable == nil ? .empty : try await brew.inventory()
        if command == "brew" {
            printInventory(inventory)
            return
        }

        let catalog = await AppDiscoveryService().catalog(brew: inventory)
        let safety = SafetyGuard()
        let runtime = SystemApplicationRuntime()
        let hasFullDiskAccess = PermissionManager().hasFullDiskAccess()
        switch command {
        case "apps":
            for app in catalog.applications {
                print(columns(app.source.label, app.identity.displayName, app.identity.bundleIdentifier))
            }
        case "scan":
            let name = arguments.dropFirst().joined(separator: " ")
            guard let app = catalog.applications.first(where: {
                $0.identity.displayName.caseInsensitiveCompare(name) == .orderedSame
            }) else {
                print("Application introuvable : \(name)")
                return
            }
            let scanner = ArtifactScanner(safety: safety, runtime: runtime, hasFullDiskAccess: hasFullDiskAccess)
            for item in await scanner.scan(app.identity, brew: inventory, index: catalog.index) {
                let sharing = item.isLocked ? " [partagé avec \(item.sharedWith.joined(separator: ", "))]" : ""
                print(columns("\(item.confidence.rawValue) %", item.url.path, item.evidence.explanation + sharing))
            }
        case "orphans":
            let detector = OrphanDetector(safety: safety, runtime: runtime, hasFullDiskAccess: hasFullDiskAccess)
            for item in await detector.scan(brew: inventory, index: catalog.index) {
                print(columns("\(item.confidence.rawValue) %", item.url.path, item.doubt.map { "\($0)" } ?? ""))
            }
        default:
            for item in await LaunchItemService().items(safety: safety, index: catalog.index) {
                let state = item.isProgramMissing ? "cassé" : item.isEnabled ? "actif" : "désactivé"
                print(columns(state, item.label, item.ownerName ?? "propriétaire inconnu", item.signature?.authority ?? ""))
            }
        }
    }

    private static func printProjects() async {
        for item in await ProjectArtifactInventory(safety: SafetyGuard()).scan() {
            let activity = item.lastActivity?.formatted(.iso8601.year().month().day()) ?? ""
            print(columns(item.size.formatted(.byteCount(style: .file)), activity, item.file.url.path))
        }
    }

    private static func printPorts() async throws {
        for port in try await NetworkInspector().snapshot().ports {
            let hosts = port.hosts.joined(separator: ", ")
            print(columns("\(port.number)", port.transport.rawValue, hosts, "\(port.process.pid)", port.process.name))
        }
    }

    private static func printInventory(_ inventory: BrewInventory) {
        print("\(inventory.formulae.count) formulae, \(inventory.casks.count) casks")
        for package in inventory.outdated {
            print(columns(package.token, package.installedVersion, package.latestVersion))
        }
    }

    private static func columns(_ values: String...) -> String {
        values.joined(separator: "\t")
    }
}

private extension OrphanItem {
    var url: URL { file.url }
}
