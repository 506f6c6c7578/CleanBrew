import Foundation
import NucleusCore

struct ToolCommands {
    private static let maximumProcesses = 20

    let context: Context
    let invocation: Invocation

    func launchItems() async throws {
        let catalog = await context.catalog(try await context.inventory())
        let items = await context.launchItems.items(safety: context.safety, index: catalog.index)
        guard invocation.operands.isEmpty else {
            guard let item = items.first(where: { $0.label.caseInsensitiveCompare(invocation.name) == .orderedSame }) else {
                throw InvocationError.unknownLaunchItem(invocation.name)
            }
            let configuration = try context.configuration.configuration(of: item)
            print(item.file.url.path)
            configuration.schedule.explanations.forEach { print("- " + $0) }
            print("\n" + configuration.text)
            return
        }
        for item in items {
            let state = switch (item.isProgramMissing, item.isEnabled) {
            case (true, _): String(localized: "cassé")
            case (false, true): String(localized: "actif")
            case (false, false): String(localized: "désactivé")
            }
            Terminal.printColumns(state, item.label, item.ownerName ?? String(localized: "propriétaire inconnu"), item.signature?.authority ?? "")
        }
    }

    func processes() async throws {
        for activity in try await ProcessMonitor().sample().prefix(Self.maximumProcesses) {
            Terminal.printColumns(
                "\(activity.process.pid)", activity.usageLabel, Terminal.size(activity.memory), activity.writesLabel ?? "", activity.process.name
            )
        }
    }

    func battery() {
        if let status = BatteryStatus.current() {
            Terminal.printColumns(String(localized: "Charge"), status.chargeLabel)
            Terminal.printColumns(String(localized: "Capacité restante"), status.healthLabel, status.capacityLabel)
            Terminal.printColumns(String(localized: "Cycles"), "\(status.cycleCount)")
            Terminal.printColumns(String(localized: "Puissance"), status.powerLabel)
            if let temperature = status.temperatureLabel { Terminal.printColumns(String(localized: "Température"), temperature) }
        } else {
            print(String(localized: "Ce Mac n'a pas de batterie."))
        }
        for blocker in SleepInspector().blockers() {
            Terminal.printColumns(String(localized: blocker.effect.label), blocker.process.name, blocker.reasons.joined(separator: ", "))
        }
    }

    func disk() async throws {
        let folder = URL(filePath: invocation.operands.isEmpty ? FileManager.default.currentDirectoryPath : invocation.name)
        let progress = WorkProgress()
        let scan = try await Terminal.tracking(progress) { try await DiskScanner().scan(folder, progress: progress) }
        for node in scan.root.children { Terminal.printColumns(Terminal.size(node.size), node.displayName) }
        Terminal.printColumns(Terminal.size(scan.root.size), scan.root.id)
        if scan.unreadableCount > 0 { print(String(localized: "\(scan.unreadableCount) dossiers n'ont pas pu être lus.")) }
    }

    func environment() async throws {
        let report = try await EnvironmentInspector().report()
        for entry in report.path { Terminal.printColumns(String(localized: entry.status.label), entry.path, entry.origin?.label ?? "") }
        print("")
        for variable in report.variables { Terminal.printColumns(variable.name, variable.displayedValue, variable.origin?.label ?? "") }
    }

    func keys() async throws {
        for key in await SSHKeyInspector().keys() {
            let concerns = key.concerns.map { String(localized: $0.label) }.joined(separator: ", ")
            Terminal.printColumns("\(key.type) \(key.bits)", key.url.lastPathComponent, key.fingerprint, concerns)
        }
        for certificate in try CertificateInspector.certificates() where certificate.validity() != .valid {
            let date = certificate.expirationDate.formatted(.iso8601.year().month().day())
            Terminal.printColumns(String(localized: certificate.validity().label), date, certificate.name)
        }
    }

    func stop() async throws {
        guard let pid = pid_t(invocation.name), let process = SystemProcessControl().process(pid) else { throw InvocationError.invalidProcess }
        let service = ProcessStopService()
        try service.validate(process)
        guard try context.authorize(invocation, String(localized: "Arrêter \(process.name) ?")) else { return }
        switch try await service.stop(process, method: .terminate, dryRun: context.isSimulation(invocation)) {
        case .simulated: print(String(localized: "Simulation : \(process.name) serait arrêté, rien n'a été modifié."))
        case .stopped: print(String(localized: "\(process.name) est arrêté."))
        case .stillRunning:
            Terminal.printError(String(localized: "\(process.name) n'a pas répondu à la demande d'arrêt."))
            throw ExitCode.failure
        }
    }

    func hosts() async throws {
        let hosts = try await context.configuration.hosts()
        guard let action = invocation.operands.first, action != "list" else {
            for entry in hosts.entries {
                let state = entry.isEnabled ? String(localized: "actif") : String(localized: "désactivé")
                Terminal.printColumns(state, entry.address, entry.names.joined(separator: " "), entry.profile ?? "")
            }
            return
        }
        guard ["enable", "disable"].contains(action), invocation.operands.count > 1 else { throw InvocationError.invalidHostsArguments }
        let name = invocation.operands.dropFirst().joined(separator: " ")
        let targets = hosts.entries.filter { !$0.isProtected && ($0.names.contains(name) || $0.profile == name) }
        guard !targets.isEmpty else { throw InvocationError.unknownHost(name) }
        var updated = hosts
        updated.setEnabled(action == "enable", targets)
        guard try context.authorize(invocation, String(localized: "Modifier le fichier hosts pour \(name) ?")) else { return }
        let isSimulation = context.isSimulation(invocation)
        try await context.configuration.replace(hosts, with: updated, detail: name, dryRun: isSimulation)
        print(isSimulation ? String(localized: "Simulation : le fichier hosts n'a pas été modifié.") : String(localized: "Le fichier hosts est à jour."))
    }

    func sanitize() throws {
        guard !invocation.operands.isEmpty else { throw InvocationError.missingFile }
        let cleaner = MetadataCleaner()
        var hasFailed = false
        for path in invocation.operands {
            let url = URL(filePath: path)
            do {
                let report = try cleaner.inspect(url)
                let removed = report.findings.map { String(localized: $0.label) } + report.attributes
                let copy = context.isSimulation(invocation) ? cleaner.plannedCopy(of: url) : try cleaner.makeCleanCopy(of: url)
                Terminal.printColumns(copy.path, removed.joined(separator: ", "))
            } catch {
                Terminal.printError("\(path) : \(error.localizedDescription)")
                hasFailed = true
            }
        }
        if context.isSimulation(invocation) { print(String(localized: "Simulation : aucune copie n'a été créée.")) }
        if hasFailed { throw ExitCode.failure }
    }
}
