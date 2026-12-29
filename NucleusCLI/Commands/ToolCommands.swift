import Foundation
import NucleusCore

struct ToolCommands {
    private static let maximumProcesses = 20

    let context: Context
    let invocation: Invocation

    private var output: Output { invocation.output }

    func launchItems() async throws {
        let catalog = await context.catalog(try await context.inventory())
        let items = await context.launchItems.items(safety: context.safety, index: catalog.index)
        guard invocation.operands.isEmpty else {
            guard let item = items.first(where: { $0.label.caseInsensitiveCompare(invocation.name) == .orderedSame }) else {
                throw InvocationError.unknownLaunchItem(invocation.name)
            }
            let configuration = try context.configuration.configuration(of: item)
            return try output.write(.object(json(of: item).merging([
                "schedule": JSONField(configuration.schedule.explanations), "definition": .text(configuration.text),
            ]) { $1 })) {
                print(item.file.url.path)
                configuration.schedule.explanations.forEach { print("- " + $0) }
                print("\n" + configuration.text)
            }
        }
        try output.list(items) { item in
            let state = switch (item.isProgramMissing, item.isEnabled) {
            case (true, _): String(localized: "cassé")
            case (false, true): String(localized: "actif")
            case (false, false): String(localized: "désactivé")
            }
            return [state, item.label, item.ownerName ?? String(localized: "propriétaire inconnu"), item.signature?.authority ?? ""]
        } json: { json(of: $0) }
    }

    private func json(of item: LaunchItem) -> [String: JSONField] {
        [
            "label": .text(item.label), "path": .text(item.file.url.path), "program": JSONField(item.program), "owner": JSONField(item.ownerName),
            "publisher": JSONField(item.signature?.authority), "isEnabled": .boolean(item.isEnabled), "isProgramMissing": .boolean(item.isProgramMissing),
        ]
    }

    func processes() async throws {
        try output.list(Array(try await ProcessMonitor().sample().prefix(Self.maximumProcesses))) { activity in
            ["\(activity.process.pid)", activity.usageLabel, Terminal.size(activity.memory), activity.writesLabel ?? "", activity.process.name]
        } json: { activity in
            [
                "pid": JSONField(Int(activity.process.pid)), "name": .text(activity.process.name), "processorPercent": .number(activity.processorUsage),
                "memoryBytes": .integer(activity.memory), "writtenBytesPerSecond": JSONField(activity.writesPerSecond),
            ]
        }
    }

    func battery() throws {
        let status = BatteryStatus.current()
        let blockers = SleepInspector().blockers()
        try output.write(.object([
            "battery": status.map { status in
                .object([
                    "chargePercent": JSONField(status.charge), "health": .number(status.health), "cycleCount": JSONField(status.cycleCount),
                    "maximumCapacity": JSONField(status.maximumCapacity), "designCapacity": JSONField(status.designCapacity),
                    "watts": .number(status.power), "temperatureCelsius": JSONField(status.temperature), "isCharging": .boolean(status.isCharging),
                    "isPluggedIn": .boolean(status.isPluggedIn),
                ])
            } ?? .null,
            "sleepBlockers": .list(blockers.map { blocker in
                .object(["effect": .text(blocker.effect.rawValue), "process": .text(blocker.process.name), "reasons": JSONField(blocker.reasons)])
            }),
        ])) {
            if let status {
                Terminal.printColumns(String(localized: "Charge"), status.chargeLabel)
                Terminal.printColumns(String(localized: "Capacité restante"), status.healthLabel, status.capacityLabel)
                Terminal.printColumns(String(localized: "Cycles"), "\(status.cycleCount)")
                Terminal.printColumns(String(localized: "Puissance"), status.powerLabel)
                if let temperature = status.temperatureLabel { Terminal.printColumns(String(localized: "Température"), temperature) }
            } else {
                print(String(localized: "Ce Mac n'a pas de batterie."))
            }
            for blocker in blockers {
                Terminal.printColumns(String(localized: blocker.effect.label), blocker.process.name, blocker.reasons.joined(separator: ", "))
            }
        }
    }

    func disk() async throws {
        let folder = URL(filePath: invocation.operands.isEmpty ? FileManager.default.currentDirectoryPath : invocation.name)
        let progress = WorkProgress()
        let scan = try await Terminal.tracking(progress) { try await DiskScanner().scan(folder, progress: progress) }
        try output.write(.object([
            "path": .text(scan.root.id), "sizeBytes": .integer(scan.root.size), "unreadableCount": JSONField(scan.unreadableCount),
            "children": .list(scan.root.children.map { .object(["name": .text($0.displayName), "sizeBytes": .integer($0.size)]) }),
        ])) {
            for node in scan.root.children { Terminal.printColumns(Terminal.size(node.size), node.displayName) }
            Terminal.printColumns(Terminal.size(scan.root.size), scan.root.id)
            if scan.unreadableCount > 0 { print(String(localized: "\(scan.unreadableCount) dossiers n'ont pas pu être lus.")) }
        }
    }

    func environment() async throws {
        let report = try await EnvironmentInspector().report()
        try output.write(.object([
            "path": .list(report.path.map { entry in
                .object(["path": .text(entry.path), "status": .text(entry.status.key), "origin": JSONField(entry.originLabel)])
            }),
            "variables": .list(report.variables.map { variable in
                .object(["name": .text(variable.name), "value": .text(variable.displayedValue), "origin": JSONField(variable.origin?.label)])
            }),
        ])) {
            for entry in report.path { Terminal.printColumns(String(localized: entry.status.label), entry.path, entry.originLabel ?? "") }
            print("")
            for variable in report.variables { Terminal.printColumns(variable.name, variable.displayedValue, variable.origin?.label ?? "") }
        }
    }

    func keys() async throws {
        let keys = await SSHKeyInspector().keys()
        let certificates = try CertificateInspector.certificates().filter { $0.validity() != .valid }
        try output.write(.object([
            "sshKeys": .list(keys.map { key in
                .object([
                    "name": .text(key.url.lastPathComponent), "type": .text(key.type), "bits": JSONField(key.bits), "fingerprint": .text(key.fingerprint),
                    "concerns": JSONField(key.concerns.map { "\($0)" }),
                ])
            }),
            "certificates": .list(certificates.map { certificate in
                .object([
                    "name": .text(certificate.name), "validity": .text("\(certificate.validity())"), "expirationDate": JSONField(certificate.expirationDate),
                ])
            }),
        ])) {
            for key in keys {
                let concerns = key.concerns.map { String(localized: $0.label) }.joined(separator: ", ")
                Terminal.printColumns("\(key.type) \(key.bits)", key.url.lastPathComponent, key.fingerprint, concerns)
            }
            for certificate in certificates {
                let date = certificate.expirationDate.formatted(.iso8601.year().month().day())
                Terminal.printColumns(String(localized: certificate.validity().label), date, certificate.name)
            }
        }
    }

    func ports() async throws {
        try output.list(try await NetworkInspector().snapshot().ports) { port in
            ["\(port.number)", port.transport.rawValue, port.hosts.joined(separator: ", "), "\(port.process.pid)", port.process.name]
        } json: { port in
            [
                "port": JSONField(Int(port.number)), "transport": .text(port.transport.rawValue), "hosts": JSONField(port.hosts),
                "pid": JSONField(Int(port.process.pid)), "process": .text(port.process.name),
            ]
        }
    }

    func dns() async throws {
        let report = try await DNSDiagnostic().report(for: invocation.name)
        try output.write(.object([
            "domain": .text(report.domain), "system": report.system.json,
            "servers": .list(report.servers.map { .object(["server": .text($0.server), "reply": $0.reply.json]) }),
        ])) {
            for (source, reply) in [(String(localized: "Ce Mac"), report.system)] + report.servers.map({ ($0.server, $0.reply) }) {
                Terminal.printColumns(source, String(localized: reply.status.label), reply.durationLabel ?? "", reply.addresses.joined(separator: ", "))
            }
        }
    }

    func containers() async throws {
        let services = ContainerEngine.allCases.map { ContainerService(engine: $0) }.filter(\.isInstalled)
        guard !services.isEmpty else { throw InvocationError.missingContainerEngine }
        let inventories = await services.concurrentCompactMap { await $0.containers() }
        for inventory in inventories where inventory.containers == nil {
            Terminal.printError(String(localized: "\(inventory.engine.name) ne répond pas"))
        }
        if inventories.allSatisfy({ $0.containers == nil }) { throw ExitCode.failure }
        guard !invocation.operands.isEmpty else {
            return try output.list(inventories.flatMap { inventory in (inventory.containers ?? []).map { (inventory.engine, $0) } }) { engine, container in
                [engine.name, String(localized: container.state.label), container.name, container.image, container.ports]
            } json: { engine, container in
                [
                    "engine": .text(engine.rawValue), "id": .text(container.id), "name": .text(container.name), "image": .text(container.image),
                    "state": .text(container.state.rawValue), "status": .text(container.status), "ports": .text(container.ports),
                ]
            }
        }
        for (service, inventory) in zip(services, inventories) {
            guard let container = inventory.containers?.first(where: { $0.name == invocation.name || $0.shortID == invocation.name }) else { continue }
            return try output.list(try await service.logs(of: container)) { [$0.date ?? "", $0.text] } json: {
                ["date": JSONField($0.date), "text": .text($0.text)]
            }
        }
        throw InvocationError.unknownContainer(invocation.name)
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
            + (report.isContentExamined ? [] : [String(localized: "Contenu non examiné")])
        let copy = isSimulation ? cleaner.plannedCopy(of: file) : try cleaner.makeCleanCopy(of: file)
        Terminal.printColumns(copy.path, removed.joined(separator: ", "))
        return copy
    }
}

private extension PathEntry.Status {
    var key: String {
        switch self {
        case .valid: "valid"
        case .missing: "missing"
        case .optional: "optional"
        case .notDirectory: "notDirectory"
        case .relative: "relative"
        case .duplicate: "duplicate"
        }
    }
}
