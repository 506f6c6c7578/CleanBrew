import NucleusCore
import SwiftUI

struct ConnectionsView: View {
    private struct Lookup: Equatable {
        let isEnabled: Bool
        let hosts: Set<String>
    }

    let model: NetworkModel
    @State private var search = ""

    var body: some View {
        content
            .searchable(text: $search, prompt: "Application, adresse ou domaine")
            .task(id: Lookup(isEnabled: model.showsDomains, hosts: model.internetHosts)) { await model.resolveDomains() }
    }

    @ViewBuilder
    private var content: some View {
        if rows.isEmpty, !search.isEmpty {
            EmptySearchView(search: $search)
        } else if rows.isEmpty, !model.isFirstLoad {
            EmptyStateView(title: "Aucune connexion active", symbol: "globe")
        } else {
            List {
                if !rows.isEmpty {
                    ListExplanation(text: "Serveurs et appareils auxquels vos applications sont connectées en ce moment. Nucleus lit ces connexions sans pouvoir les couper.")
                }
                ForEach(rows, content: section)
            }
            .listStyle(.inset)
        }
    }

    private var rows: [ConnectedApplication] {
        guard !search.isEmpty else { return model.snapshot.applications }
        return model.snapshot.applications.filter { application in
            application.name.localizedCaseInsensitiveContains(search) || application.connections.contains { connection in
                [connection.endpoint.label, model.domain(of: connection) ?? ""].contains { $0.localizedCaseInsensitiveContains(search) }
            }
        }
    }

    private func section(for application: ConnectedApplication) -> some View {
        Section {
            ForEach(application.connections, content: row)
        } header: {
            HStack(spacing: 8) {
                ProcessIcon(application: application.application)
                Text(application.name).font(.headline).foregroundStyle(.primary)
                Badge(verbatim: application.connections.count.formatted(), color: .brandSoft)
            }
            .padding(.vertical, 4)
            .help(application.id)
        }
    }

    private func row(for connection: RemoteConnection) -> some View {
        HStack(spacing: 8) {
            Group {
                if let domain = model.domain(of: connection) { Text(domain) }
                Text(connection.endpoint.label).font(.technical).foregroundStyle(.secondary)
            }
            .truncationMode(.middle)
            .textSelection(.enabled)
            Spacer(minLength: 8)
            if connection.count > 1 { Text("\(connection.count) connexions").font(.caption).foregroundStyle(.secondary) }
            if connection.endpoint.reach == .localNetwork { Badge(text: "Réseau local", color: .secondary) }
            Badge(verbatim: connection.transport.rawValue, color: connection.transport == .tcp ? .brandSoft : .secondary)
        }
        .lineLimit(1)
        .frame(height: 24)
    }
}
