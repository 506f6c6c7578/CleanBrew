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
        let line = try await context.record(.processes, process.logName, invocation) { log in
            let line = try await service.stop(process, method: .terminate, dryRun: context.isSimulation(invocation)).logLine(for: process)
            await log.write([line])
            return line
        }
        guard !line.isProblem else {
            Terminal.printError(line.label)
            throw ExitCode.failure
        }
        print(line.label)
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
        try await context.record(.hosts, name, invocation) { log in
            await log.write(action == "enable" ? String(localized: "Activé") : String(localized: "Désactivé"))
            try await context.configuration.replace(hosts, with: updated, detail: name, dryRun: isSimulation)
        }
        print(isSimulation ? String(localized: "Simulation : le fichier hosts n'a pas été modifié.") : String(localized: "Le fichier hosts est à jour."))
    }

    func sanitize() async throws {
        guard !invocation.operands.isEmpty else { throw InvocationError.missingFile }
        let files = invocation.operands.map { URL(filePath: $0) }
        let isSimulation = context.isSimulation(invocation)
        let hasFailed = try await context.record(.metadata, files.map(\.lastPathComponent).joined(separator: ", "), invocation) { log in
            var hasFailed = false
            for file in files {
                do {
                    let copy = try makeCleanCopy(of: file, isSimulation: isSimulation)
                    if !isSimulation { await log.write([LogLine(.created, copy.path)]) }
                } catch {
                    let message = error.localizedDescription
                    await log.write([LogLine(.failed, file.path, reason: message)])
                    Terminal.printError("\(file.path) : \(message)")
                    hasFailed = true
                }
            }
            return hasFailed
        }
        if isSimulation { print(String(localized: "Simulation : aucune copie n'a été créée.")) }
        if hasFailed { throw ExitCode.failure }
    }

    private func makeCleanCopy(of file: URL, isSimulation: Bool) throws -> URL {
        let cleaner = MetadataCleaner()
        let report = try cleaner.inspect(file)
        let removed = report.findings.map { String(localized: $0.label) } + report.attributes
        let copy = isSimulation ? cleaner.plannedCopy(of: file) : try cleaner.makeCleanCopy(of: file)
        Terminal.printColumns(copy.path, removed.joined(separator: ", "))
        return copy
    }
}
