import Foundation
import NucleusCore

@main
struct NucleusCLI {
    private static let usage = """
    Usage : nucleus <commande>

      status             Résume l'espace disque, les caches et Homebrew
      clean              Met à la Corbeille les caches des applications fermées et des outils de développement
      uninstall <nom>    Désinstalle une application et ses résidus sûrs

      apps               Liste les applications et leur source
      scan <nom>         Analyse les résidus d'une application
      orphans            Liste les dossiers orphelins
      brew               Résume l'inventaire Homebrew
      launch             Liste les agents et démons
      projects           Liste les dépendances de projets recréables
      ports              Liste les ports en écoute et leur processus

    Options de clean et uninstall :
      --dry-run          Montre ce qui serait supprimé, sans rien modifier
      --yes              Ne demande pas de confirmation

    Les exclusions et le mode simulation de l'application s'appliquent aussi ici.
    """

    static func main() async {
        do {
            try await run(Invocation(Array(CommandLine.arguments.dropFirst())))
        } catch ExitCode.failure {
            exit(1)
        } catch {
            Terminal.printError(error.localizedDescription)
            exit(1)
        }
    }

    private static func run(_ invocation: Invocation) async throws {
        let context = Context()
        let cleaning = CleaningCommands(context: context, invocation: invocation)
        switch invocation.command {
        case .help: print(usage)
        case .status: try await printStatus(context)
        case .clean: try await cleaning.clean()
        case .uninstall: try await cleaning.uninstall()
        case .apps: try await printApplications(context)
        case .scan: try await printArtifacts(of: invocation.name, context)
        case .orphans: try await printOrphans(context)
        case .brew: printInventory(try await context.inventory())
        case .launch: try await printLaunchItems(context)
        case .projects: await printProjects(context)
        case .ports: try await printPorts()
        }
    }

    private static func printStatus(_ context: Context) async throws {
        let inventory = try await context.inventory()
        let catalog = await context.catalog(inventory)
        async let applicationCaches = CacheInventory(safety: context.safety).scan(brew: inventory, index: catalog.index)
        async let developerCaches = DeveloperCacheInventory(safety: context.safety).scan()
        let sizes = await Dictionary(
            applicationCaches.map { ($0.id, $0.size) } + developerCaches.map { ($0.id, $0.size) }
        ) { first, _ in first }
        if let capacity = VolumeCapacity.current() {
            Terminal.printColumns("Espace disponible", Terminal.size(capacity.available))
        }
        Terminal.printColumns("Caches", Terminal.size(sizes.values.reduce(0, +)))
        Terminal.printColumns("Applications", "\(catalog.applications.count)")
        Terminal.printColumns("Mises à jour Homebrew", "\(inventory.outdated.count)")
        Terminal.printColumns("Accès complet au disque", context.hasFullDiskAccess ? "oui" : "non")
        Terminal.printColumns("Mode simulation", context.preferences.isDryRun ? "oui" : "non")
    }

    private static func printApplications(_ context: Context) async throws {
        for app in await context.catalog(try await context.inventory()).applications {
            Terminal.printColumns(app.source.label, app.identity.displayName, app.identity.bundleIdentifier)
        }
    }

    private static func printArtifacts(of name: String, _ context: Context) async throws {
        let inventory = try await context.inventory()
        let catalog = await context.catalog(inventory)
        let app = try catalog.application(named: name)
        for item in await context.scanner.scan(app.identity, brew: inventory, index: catalog.index) {
            let sharing = item.isLocked ? " [partagé avec \(item.sharedWith.joined(separator: ", "))]" : ""
            Terminal.printColumns("\(item.confidence.rawValue) %", item.url.path, item.evidence.explanation + sharing)
        }
    }

    private static func printOrphans(_ context: Context) async throws {
        let inventory = try await context.inventory()
        let catalog = await context.catalog(inventory)
        for item in await context.orphanDetector.scan(brew: inventory, index: catalog.index) {
            Terminal.printColumns("\(item.confidence.rawValue) %", item.file.url.path, item.doubt.map { "\($0)" } ?? "")
        }
    }

    private static func printLaunchItems(_ context: Context) async throws {
        let catalog = await context.catalog(try await context.inventory())
        for item in await LaunchItemService().items(safety: context.safety, index: catalog.index) {
            let state = item.isProgramMissing ? "cassé" : item.isEnabled ? "actif" : "désactivé"
            Terminal.printColumns(state, item.label, item.ownerName ?? "propriétaire inconnu", item.signature?.authority ?? "")
        }
    }

    private static func printProjects(_ context: Context) async {
        for item in await ProjectArtifactInventory(safety: context.safety).scan() {
            let activity = item.lastActivity?.formatted(.iso8601.year().month().day()) ?? ""
            Terminal.printColumns(Terminal.size(item.size), activity, item.file.url.path)
        }
    }

    private static func printPorts() async throws {
        for port in try await NetworkInspector().snapshot().ports {
            let hosts = port.hosts.joined(separator: ", ")
            Terminal.printColumns("\(port.number)", port.transport.rawValue, hosts, "\(port.process.pid)", port.process.name)
        }
    }

    private static func printInventory(_ inventory: BrewInventory) {
        print("\(inventory.formulae.count) formulae, \(inventory.casks.count) casks")
        for package in inventory.outdated {
            Terminal.printColumns(package.token, package.installedVersion, package.latestVersion)
        }
    }
}
