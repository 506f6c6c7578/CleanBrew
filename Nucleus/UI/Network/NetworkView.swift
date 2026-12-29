import NucleusCore
import SwiftUI

enum NetworkTab: String, CaseIterable, Identifiable {
    case ports
    case connections
    case dns

    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .ports: "Ports"
        case .connections: "Connexions"
        case .dns: "DNS"
        }
    }
}

struct NetworkView: View {
    @Environment(AppState.self) private var state
    @State private var model = NetworkModel()

    var body: some View {
        @Bindable var state = state

        VStack(spacing: 0) {
            SectionBar(tabs: NetworkTab.allCases, selection: $state.networkTab, title: \.title) {
                if state.networkTab == .connections {
                    Toggle("Afficher les domaines", isOn: $model.showsDomains)
                        .toggleStyle(.switch)
                        .controlSize(.small)
                        .tint(.brand)
                        .help("Envoie les adresses affichées à votre serveur DNS pour retrouver leur nom. Ce nom est souvent celui de l'hébergeur.")
                }
                if state.networkTab != .dns {
                    Button("Actualiser", systemImage: "arrow.clockwise") { Task { await model.load(state) } }
                        .disabled(model.isLoading || model.releasingID != nil)
                }
            }
            Group {
                switch state.networkTab {
                case .ports: PortsView(model: model)
                case .connections: ConnectionsView(model: model)
                case .dns: DNSView()
                }
            }
            .slides(along: .horizontal, position: state.networkTab.position)
            .loading(model.isFirstLoad && state.networkTab != .dns ? Activity(title: "Lecture du réseau...") : nil)
        }
        .task { await model.load(state) }
    }
}
