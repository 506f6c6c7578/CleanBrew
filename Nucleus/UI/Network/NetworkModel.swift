import NucleusCore
import Observation

@MainActor
@Observable
final class NetworkModel {
    var showsDomains = false
    private(set) var snapshot = NetworkSnapshot.empty
    private(set) var isLoading = false
    private(set) var isFirstLoad = true
    private(set) var releasingID: ListeningPort.ID?
    private var domains: [String: String?] = [:]

    var internetHosts: Set<String> {
        Set(snapshot.applications.flatMap(\.connections).map(\.endpoint).filter { $0.reach == .internet }.map(\.host))
    }

    func load(_ state: AppState) async {
        guard !isLoading else { return }
        isLoading = true
        defer {
            isLoading = false
            isFirstLoad = false
        }
        do {
            snapshot = try await NetworkInspector().snapshot()
        } catch is CancellationError {
            return
        } catch {
            state.report(error, title: "Réseau indisponible")
        }
    }

    func release(_ port: ListeningPort, method: ProcessStopService.Method, _ state: AppState) async {
        guard releasingID == nil else { return }
        releasingID = port.id
        defer { releasingID = nil }
        let isDryRun = state.settings.isDryRun
        let outcome = await state.track(.processes, port.process.logName, isSimulation: isDryRun, failure: "Arrêt impossible") { log in
            let outcome = try await PortReleaseService().release(port, method: method, dryRun: isDryRun)
            await log.write(outcome.logLines(for: port))
            return outcome
        }
        if let outcome { state.alert = outcome.alert(for: port) }
        await load(state)
    }

    func domain(of connection: RemoteConnection) -> String? {
        showsDomains ? domains[connection.endpoint.host] ?? nil : nil
    }

    func resolveDomains() async {
        guard showsDomains else { return }
        let pending = internetHosts.filter { !domains.keys.contains($0) }
        await HostNameResolver.resolve(Array(pending)) { host, name in await self.remember(name, for: host) }
    }

    private func remember(_ name: String?, for host: String) {
        domains.updateValue(name, forKey: host)
    }
}

private extension PortReleaseService.Outcome {
    func alert(for port: ListeningPort) -> AlertContent? {
        let name = port.process.name
        return switch self {
        case .released:
            nil
        case .simulated:
            AlertContent(title: "Simulation", message: "\(name) serait arrêté et le port \(port.number) libéré. Rien n'a été modifié.")
        case .stillRunning:
            .stillRunning(port.process)
        case let .takenOver(process):
            AlertContent(
                title: "Le port \(port.number) est de nouveau occupé",
                message: "\(name) a été arrêté, mais \(process.name) utilise maintenant ce port. Si un service le relance, désactivez-le dans Éléments de démarrage ou dans Services et dépôts."
            )
        }
    }
}
