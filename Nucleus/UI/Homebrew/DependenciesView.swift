import NucleusCore
import SwiftUI

struct DependenciesView: View {
    @Environment(AppState.self) private var state
    @State private var graph = DependencyGraph.empty
    @State private var selection: String?
    @State private var direction = DependencyGraph.Direction.dependents
    @State private var search = ""
    @State private var isLoading = true

    var body: some View {
        HStack(spacing: 0) {
            List(names, id: \.self, selection: $selection) { name in
                HStack {
                    Text(name).lineLimit(1)
                    Spacer(minLength: 4)
                    if graph.related(to: name, .dependents).isEmpty { Badge(text: "Libre", color: .safe) }
                }
            }
            .frame(width: 280)
            Divider()
            detail.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .loading(isLoading ? Activity(title: "Lecture des dépendances...") : nil)
        .searchable(text: $search, prompt: "Nom du paquet")
        .task(id: state.console.isRunning) {
            guard !state.console.isRunning else { return }
            await load()
        }
    }

    @ViewBuilder
    private var detail: some View {
        if let selection {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text(selection).font(.title3.weight(.semibold))
                        Spacer()
                        if let package = package(named: selection) { Button("Voir le paquet") { state.showPackage(package) } }
                    }
                    Label(impact(of: selection), systemImage: isRemovable(selection) ? "checkmark.circle.fill" : "link")
                        .foregroundStyle(isRemovable(selection) ? .safe : .caution)
                    Picker("Affichage", selection: $direction) {
                        Text("Utilisé par").tag(DependencyGraph.Direction.dependents)
                        Text("A besoin de").tag(DependencyGraph.Direction.dependencies)
                    }
                    .pickerStyle(.segmented)
                    .tint(.brand)
                    .labelsHidden()
                    .fixedSize()
                }
                .padding(16)
                Divider()
                tree(from: selection)
            }
        } else {
            EmptyStateView(
                title: "Qui dépend de quoi ?",
                symbol: "point.3.connected.trianglepath.dotted",
                message: "Choisissez un paquet pour savoir ce que sa suppression entraînerait. « Libre » : aucun autre paquet n'en a besoin."
            )
        }
    }

    @ViewBuilder
    private func tree(from name: String) -> some View {
        let nodes = graph.tree(from: name, direction)
        if nodes.isEmpty {
            EmptyStateView(title: direction == .dependents ? "Aucun paquet ne l'utilise" : "Aucune dépendance", symbol: "checkmark.circle")
        } else {
            List(nodes, children: \.children) { node in
                HStack(spacing: 8) {
                    Image(systemName: "shippingbox").foregroundStyle(.brandSoft).accessibilityHidden(true)
                    Text(node.name)
                    if node.isRepeated { Text("déjà détaillé plus haut").font(.caption).foregroundStyle(.tertiary) }
                }
            }
            .listStyle(.inset)
        }
    }

    private var names: [String] {
        search.isEmpty ? graph.names : graph.names.filter { $0.localizedCaseInsensitiveContains(search) }
    }

    private func isRemovable(_ name: String) -> Bool { graph.related(to: name, .dependents).isEmpty }

    private func impact(of name: String) -> String {
        let dependents = graph.related(to: name, .dependents)
        guard !dependents.isEmpty else { return String(localized: "Aucun autre paquet n'en a besoin.") }
        return String(localized: "Nécessaire à \(dependents.joined(separator: ", ")).")
    }

    private func package(named name: String) -> BrewPackage? {
        (state.inventory.formulae + state.inventory.casks).first { $0.token == name || $0.token.hasSuffix("/" + name) }
    }

    private func load() async {
        defer { isLoading = false }
        do {
            graph = try await state.brew.dependencies()
            if let current = selection, !graph.names.contains(current) { selection = nil }
        } catch is CancellationError {
            return
        } catch {
            state.report(error, title: "Dépendances indisponibles")
        }
    }
}
