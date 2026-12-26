import NucleusCore
import SwiftUI

struct ServicesView: View {
    @Environment(AppState.self) private var state
    @State private var services: [BrewServiceItem] = []
    @State private var isLoading = true
    @State private var search = ""

    var body: some View {
        content
            .searchable(text: $search, prompt: "Nom du service")
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .loading(isLoading ? Activity(title: "Lecture des services...") : nil)
            .task(id: state.console.isRunning) {
                guard !state.console.isRunning else { return }
                await load()
            }
    }

    @ViewBuilder
    private var content: some View {
        let matches = services.filter { search.isEmpty || $0.name.localizedCaseInsensitiveContains(search) }
        if matches.isEmpty, !search.isEmpty {
            EmptySearchView(search: $search)
        } else if matches.isEmpty, !isLoading {
            EmptyStateView(title: "Aucun service", symbol: "gearshape.2", message: "Aucun de vos outils ne fournit de service.")
        } else {
            List {
                if !matches.isEmpty {
                    ListExplanation(text: "Programmes d'arrière-plan fournis par vos outils, par exemple une base de données.")
                }
                ForEach(matches) { row(for: $0) }
            }
            .listStyle(.inset)
        }
    }

    private func row(for service: BrewServiceItem) -> some View {
        HStack {
            Image(systemName: "circle.fill")
                .font(.caption2)
                .foregroundStyle(service.isRunning ? .safe : .secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(service.name).fontWeight(.medium)
                Text(service.statusLabel).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if service.isRunning {
                Button("Redémarrer") { state.perform([.service(.restart, name: service.name)]) }
                Button("Arrêter") { state.perform([.service(.stop, name: service.name)]) }
            } else {
                Button("Démarrer") { state.perform([.service(.start, name: service.name)]) }
            }
        }
        .padding(.vertical, 3)
        .disabled(state.isBusy)
    }

    private func load() async {
        defer { isLoading = false }
        do {
            services = try await state.brew.services()
        } catch is CancellationError {
            return
        } catch {
            state.report(error, title: "Services indisponibles")
        }
    }
}

private extension BrewServiceItem {
    var statusLabel: String {
        switch status {
        case "started": String(localized: "En cours")
        case "scheduled": String(localized: "Planifié")
        case "error": String(localized: "En erreur")
        case "stopped", "none", nil: String(localized: "Arrêté")
        case let status?: status
        }
    }
}
