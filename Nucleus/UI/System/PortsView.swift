import NucleusCore
import SwiftUI

struct PortsView: View {
    @Environment(AppState.self) private var state
    @Environment(SettingsStore.self) private var settings
    let model: NetworkModel
    @State private var search = ""
    @State private var sortOrder = [KeyPathComparator(\ListeningPort.number)]
    @State private var pendingRelease: ListeningPort?

    var body: some View {
        VStack(spacing: 0) {
            ListExplanation(text: "Programmes qui attendent des connexions sur ce Mac. Arrêtez celui qui occupe un port dont vous avez besoin.")
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16)
                .padding(.vertical, 6)
            content
        }
        .searchable(text: $search, prompt: "Port, processus ou PID")
        .confirmationDialog(
            "Arrêter \(pendingRelease?.process.name ?? String(localized: "ce processus")) ?",
            isPresented: Binding { pendingRelease != nil } set: { if !$0 { pendingRelease = nil } },
            presenting: pendingRelease
        ) { port in
            Button(settings.isDryRun ? "Simuler l'arrêt" : "Arrêter") { Task { await model.release(port, method: .terminate, state) } }
            Button(settings.isDryRun ? "Simuler l'arrêt forcé" : "Forcer l'arrêt", role: .destructive) {
                Task { await model.release(port, method: .force, state) }
            }
            Button("Annuler", role: .cancel) {}
        } message: { port in
            Text(warning(for: port))
        }
    }

    @ViewBuilder
    private var content: some View {
        if rows.isEmpty, !search.isEmpty {
            EmptySearchView(search: $search)
        } else if rows.isEmpty, !model.isFirstLoad {
            EmptyStateView(title: "Aucun port en écoute", symbol: "cable.connector")
        } else {
            table
        }
    }

    private var table: some View {
        Table(rows, sortOrder: $sortOrder) {
            TableColumn("Port", value: \.number) { port in
                Text(String(port.number)).monospaced().fontWeight(.medium).textSelection(.enabled)
            }
            .width(min: 56, ideal: 64)
            TableColumn("Protocole", value: \.transport.rawValue) { port in
                Badge(verbatim: port.transport.rawValue, color: port.transport == .tcp ? .brandSoft : .secondary)
            }
            .width(min: 66, ideal: 76)
            TableColumn("Processus", value: \.sortName) { port in process(of: port) }
                .width(min: 180, ideal: 300)
            TableColumn("PID", value: \.process.pid) { port in
                Text(String(port.process.pid)).font(.technical).foregroundStyle(.secondary).textSelection(.enabled)
            }
            .width(min: 50, ideal: 60)
            TableColumn("Accessible depuis", value: \.accessLabel) { port in
                Text(port.accessLabel)
                    .foregroundStyle(.secondary)
                    .help(port.hosts.joined(separator: "\n"))
            }
            .width(min: 110, ideal: 120)
            TableColumn("Action") { port in action(for: port) }
                .width(min: 80, ideal: 90)
        }
        .alternatingRowBackgrounds(.disabled)
    }

    private func process(of port: ListeningPort) -> some View {
        HStack(spacing: 10) {
            ProcessIcon(application: port.process.application)
            VStack(alignment: .leading, spacing: 1) {
                Text(port.process.name)
                if let path = port.process.executable?.path {
                    Text(path).help(path).font(.technical).foregroundStyle(.secondary).truncationMode(.middle)
                }
            }
            .lineLimit(1)
        }
        .padding(.vertical, 2)
    }

    @ViewBuilder
    private func action(for port: ListeningPort) -> some View {
        if model.releasingID == port.id {
            ProgressView().controlSize(.small)
        } else if let protection = port.process.protection {
            Label("Protégé", systemImage: "lock.fill")
                .font(.caption)
                .foregroundStyle(.secondary)
                .help(Text(protection.explanation))
        } else {
            Button("Arrêter...") { pendingRelease = port }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(model.releasingID != nil)
        }
    }

    private var rows: [ListeningPort] {
        let matches = search.isEmpty ? model.snapshot.ports : model.snapshot.ports.filter { port in
            String(port.number).hasPrefix(search) || String(port.process.pid) == search
                || [port.process.name, port.process.ownerName].contains { $0.localizedCaseInsensitiveContains(search) }
        }
        return matches.sorted(using: sortOrder)
    }

    private func warning(for port: ListeningPort) -> String {
        let others = Set(model.snapshot.ports.filter { $0.process == port.process && $0.number != port.number }.map(\.number)).sorted()
        let list = others.map(String.init).joined(separator: ", ")
        let warnings: [LocalizedStringResource?] = [
            port.process.application == nil ? nil : "Ce processus fait partie de \(port.process.ownerName), qui peut cesser de fonctionner.",
            others.count == 1 ? "Il utilise aussi le port \(list)." : nil,
            others.count > 1 ? "Il utilise aussi les ports \(list)." : nil,
            "Un arrêt normal lui laisse le temps d'enregistrer son travail. Un arrêt forcé peut faire perdre des données.",
        ]
        return warnings.compactMap { $0.map { String(localized: $0) } }.joined(separator: " ")
    }
}

private extension ListeningPort {
    var sortName: String { process.name.lowercased() }
    var accessLabel: String { isReachableFromNetwork ? String(localized: "Réseau") : String(localized: "Ce Mac") }
}
