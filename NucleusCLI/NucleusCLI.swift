import Foundation
import NucleusCore

@main
struct NucleusCLI {
    private static var usage: String {
        let width = CommandLineCommand.allCases.map(\.signature.count).max().map { $0 + 2 } ?? 0
        let commands = CommandLineCommand.Purpose.allCases.map { purpose in
            block(purpose.title, purpose.commands.map { ($0.signature, $0.summary) }, width: width)
        }
        let options = CommandLineOption.Scope.allCases.map { scope in
            block(scope.title, scope.options.map { ($0.rawValue, $0.summary) }, width: width)
        }
        return ([String(localized: "Usage : \(CommandLineCommand.program) <commande>")] + commands + options + [String(localized: CommandLineOption.note)])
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
        let archives = ArchiveCommands(context: context, invocation: invocation)
        let audit = AuditCommands(context: context, output: invocation.output)
        let inventories = InventoryCommands(context: context, output: invocation.output)
        switch invocation.command {
        case .help: print(usage)
        case .status: try await inventories.status()
        case .check: try await audit.review()
        case .rosetta: try await audit.architectures()
        case .protection: try await audit.protections()
        case .trust: try await audit.trust(named: invocation.name)
        case .report: try await audit.report()
        case .crashes: try await audit.crashes()
        case .repos: try await audit.repositories()
        case .models: try await audit.models()
        case .clean: try await cleaning.clean()
        case .uninstall: try await cleaning.uninstall()
        case .apps: try await inventories.applications()
        case .scan: try await inventories.artifacts(of: invocation.name)
        case .orphans: try await inventories.orphans()
        case .brew: try await inventories.packages()
        case .duplicates: try await cleaning.duplicates()
        case .launch: try await tools.launchItems()
        case .processes: try await tools.processes()
        case .battery: try tools.battery()
        case .disk: try await tools.disk()
        case .env: try await tools.environment()
        case .keys: try await tools.keys()
        case .stop: try await tools.stop()
        case .hosts: try await tools.hosts()
        case .sanitize: try await tools.sanitize()
        case .archive: try await archives.list()
        case .extract: try await archives.extract()
        case .compress: try await archives.compress()
        case .projects: try await inventories.projects()
        case .log: try await inventories.log(matching: invocation.name)
        case .ports: try await tools.ports()
        case .containers: try await tools.containers()
        case .dns: try await tools.dns()
        }
    }
}
