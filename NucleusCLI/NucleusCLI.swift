import Foundation
import NucleusCore

@main
struct NucleusCLI {
    private static var usage: String {
        let width = CommandLineCommand.allCases.map(\.signature.count).max().map { $0 + 2 } ?? 0
        let commands = CommandLineCommand.Purpose.allCases.map { purpose in
            block(purpose.title, purpose.commands.map { ($0.signature, $0.summary) }, width: width)
        }
        let options = block(CommandLineOption.title, CommandLineOption.allCases.map { ($0.rawValue, $0.summary) }, width: width)
        return ([String(localized: "Usage : \(CommandLineCommand.program) <commande>")] + commands + [options, String(localized: CommandLineOption.note)])
            .joined(separator: "\n\n")
    }

    private static func block(_ title: LocalizedStringResource, _ entries: [(name: String, summary: LocalizedStringResource)], width: Int) -> String {
        ([String(localized: title)] + entries.map { "  " + $0.name.padding(toLength: width, withPad: " ", startingAt: 0) + String(localized: $0.summary) })
            .joined(separator: "\n")
    }

    static func main() async {
        ApplicationBundle.enter()
        do {
            try await run(Invocation(Array(CommandLine.arguments.dropFirst())))
        } catch ExitCode.failure {
            exit(1)
        } catch {
            if !(error is RecordedError || error is InvocationError) {
                await Context.log.record(error, subject: CommandLine.arguments.dropFirst().joined(separator: " "))
            }
            Terminal.printError(error.localizedDescription)
            exit(1)
        }
    }

    private static func run(_ invocation: Invocation) async throws {
        let context = Context()
        let cleaning = CleaningCommands(context: context, invocation: invocation)
        let tools = ToolCommands(context: context, invocation: invocation)
        switch invocation.command {
        case .help: print(usage)
        case .status: try await printStatus(context)
        case .check: try await AuditCommands(context: context).review()
        case .rosetta: try await AuditCommands(context: context).architectures()
        case .protection: await AuditCommands(context: context).protections()
        case .trust: try await AuditCommands(context: context).trust(named: invocation.name)
        case .report: try await AuditCommands(context: context).report()
        case .crashes: await AuditCommands(context: context).crashes()
        case .repos: await AuditCommands(context: context).repositories()
        case .models: await AuditCommands(context: context).models()
        case .clean: try await cleaning.clean()
        case .uninstall: try await cleaning.uninstall()
        case .apps: try await printApplications(context)
        case .scan: try await printArtifacts(of: invocation.name, context)
        case .orphans: try await printOrphans(context)
        case .brew: printInventory(try await context.inventory())
        case .duplicates: try await cleaning.duplicates()
        case .launch: try await tools.launchItems()
        case .processes: try await tools.processes()
        case .battery: tools.battery()
        case .disk: try await tools.disk()
        case .env: try await tools.environment()
        case .keys: try await tools.keys()
        case .stop: try await tools.stop()
        case .hosts: try await tools.hosts()
        case .sanitize: try await tools.sanitize()
        case .projects: await printProjects(context)
        case .log: await printLog(matching: invocation.name)
        case .ports: try await printPorts()
        }
    }

    private static func printStatus(_ context: Context) async throws {
        let inventory = try await context.inventory()
        let catalog = await context.catalog(inventory)
        let (applicationCaches, developerCaches) = await context.caches(inventory, catalog)
        let sizes = Dictionary(
            applicationCaches.map { ($0.id, $0.size) } + developerCaches.map { ($0.id, $0.size) }
        ) { first, _ in first }
        if let capacity = VolumeCapacity.current() {
            Terminal.printColumns(String(localized: "Espace disponible"), Terminal.size(capacity.available))
        }
        Terminal.printColumns(String(localized: "Caches"), Terminal.size(sizes.values.reduce(0, +)))
        Terminal.printColumns(String(localized: "Applications"), "\(catalog.applications.count)")
        Terminal.printColumns(String(localized: "Mises à jour Homebrew"), "\(inventory.outdated.count)")
        Terminal.printColumns(String(localized: "Accès complet au disque du terminal"), answer(context.hasFullDiskAccess))
        Terminal.printColumns(String(localized: "Mode simulation"), answer(context.preferences.isDryRun))
        if !context.hasFullDiskAccess {
            print("\n" + String(localized: "macOS accorde cet accès application par application : celui de Nucleus ne s'étend pas au terminal. Sans lui, les analyses du terminal peuvent être incomplètes."))
        }
    }

    private static func answer(_ value: Bool) -> String {
        value ? String(localized: "oui") : String(localized: "non")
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
        let progress = WorkProgress()
        let artifacts = await Terminal.tracking(progress) {
            await context.scanner.scan(app.identity, brew: inventory, index: catalog.index, progress: progress)
        }
        for item in artifacts {
            let sharing = item.isLocked ? " [\(String(localized: "partagé avec \(item.sharedWith.joined(separator: ", "))"))]" : ""
            Terminal.printColumns(item.confidence.percentage, item.url.path, String(localized: item.evidence.explanation) + sharing)
        }
    }

    private static func printOrphans(_ context: Context) async throws {
        let inventory = try await context.inventory()
        let catalog = await context.catalog(inventory)
        let progress = WorkProgress()
        let orphans = await Terminal.tracking(progress) {
            await context.orphanDetector.scan(brew: inventory, index: catalog.index, progress: progress)
        }
        for item in orphans {
            Terminal.printColumns(item.confidence.percentage, item.file.url.path, item.doubt.map { "\($0)" } ?? "")
        }
    }

    private static func printProjects(_ context: Context) async {
        let progress = WorkProgress()
        let artifacts = await Terminal.tracking(progress) {
            await ProjectArtifactInventory(safety: context.safety).scan(progress: progress)
        }
        for item in artifacts {
            let activity = item.lastActivity?.formatted(.iso8601.year().month().day()) ?? ""
            Terminal.printColumns(Terminal.size(item.size), activity, item.file.url.path)
        }
    }

    private static func printLog(matching search: String) async {
        let records = await Context.log.records().filter { $0.matches(search) }
        print(records.isEmpty ? String(localized: "Aucune opération enregistrée.") : LogReport.text(of: records.reversed()))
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
