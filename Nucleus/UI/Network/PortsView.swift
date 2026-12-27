import NucleusCore
import SwiftUI

struct PortsView: View {
    @Environment(AppState.self) private var state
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
        .stopConfirmation($pendingRelease, process: \.process, details: details) { port, method in
            Task { await model.release(port, method: method, state) }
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
            TableColumn("Processus", value: \.sortName) { port in ProcessLabel(process: port.process) }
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
            TableColumn("Action") { port in
                StopButton(process: port.process, isStopping: model.releasingID == port.id, isDisabled: model.releasingID != nil) {
                    pendingRelease = port
                }
            }
                .width(min: 80, ideal: 90)
        }
        .alternatingRowBackgrounds(.disabled)
    }

    private var rows: [ListeningPort] {
        let matches = search.isEmpty ? model.snapshot.ports : model.snapshot.ports.filter { port in
            String(port.number).hasPrefix(search) || String(port.process.pid) == search
                || [port.process.name, port.process.ownerName].contains { $0.localizedCaseInsensitiveContains(search) }
        }
        return matches.sorted(using: sortOrder)
    }

    private func details(of port: ListeningPort) -> [LocalizedStringResource] {
        let others = Set(model.snapshot.ports.filter { $0.process == port.process && $0.number != port.number }.map(\.number)).sorted()
        let list = others.map(String.init).joined(separator: ", ")
        return switch others.count {
        case 0: []
        case 1: ["Il utilise aussi le port \(list)."]
        default: ["Il utilise aussi les ports \(list)."]
        }
    }
}

private extension ListeningPort {
    var sortName: String { process.name.lowercased() }
    var accessLabel: String { isReachableFromNetwork ? String(localized: "Réseau") : String(localized: "Ce Mac") }
}
