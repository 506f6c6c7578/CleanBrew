import NucleusCore
import SwiftUI

extension ScanModel where Value == [ContainerInventory] {
    func scan(_ state: AppState) async {
        await scan(state) { [services = state.containers] progress in
            await services.concurrentCompactMap(progress: progress) { await $0.containers() }
        }
    }
}

struct ContainersView: View {
    private struct Selection: Identifiable {
        let service: ContainerService
        let container: Container

        var id: String { container.id }
    }

    @Environment(AppState.self) private var state
    @Environment(ScanModel<[ContainerInventory]>.self) private var model
    @State private var search = ""
    @State private var selection: Selection?

    var body: some View {
        VStack(spacing: 0) {
            SectionHeader(explanation: "Nucleus lit vos conteneurs et leurs derniers messages. Il ne peut ni les démarrer, ni les arrêter, ni les supprimer.") {
                if state.settings.isVisible(.storage), state.containers.contains(where: \.isInstalled) {
                    Button("Espace utilisé") { state.show(StorageTab.development) }.help("Ouvre les caches de développement, avec l'espace pris par Docker et Podman")
                }
                Button("Actualiser", systemImage: "arrow.clockwise") { Task { await model.scan(state) } }.disabled(model.isScanning)
            }
            content.loading(model.isScanning && !model.hasScanned ? Activity(title: "Lecture des conteneurs...") : nil)
        }
        .searchable(text: $search, prompt: "Nom, image ou port")
        .task { if !model.hasScanned { await model.scan(state) } }
        .sheet(item: $selection) { ContainerLogsSheet(service: $0.service, container: $0.container) }
    }

    @ViewBuilder
    private var content: some View {
        let inventories = model.value ?? []
        if inventories.isEmpty, model.hasScanned {
            EmptyStateView(
                title: "Docker et Podman introuvables", symbol: AppSection.containers.symbol,
                message: "Installez l'un des deux pour voir ses conteneurs ici."
            )
        } else if !search.isEmpty, inventories.allSatisfy({ matches(in: $0).isEmpty }) {
            EmptySearchView(search: $search)
        } else {
            List(inventories, rowContent: section).listStyle(.inset)
        }
    }

    private func section(for inventory: ContainerInventory) -> some View {
        Section(inventory.engine.name) {
            if inventory.containers == nil {
                ListExplanation(text: "\(inventory.engine.name) ne répond pas. Ouvrez-le, puis actualisez.")
            } else if inventory.containers?.isEmpty == true {
                ListExplanation(text: "Aucun conteneur.")
            }
            ForEach(matches(in: inventory)) { row(for: $0, engine: inventory.engine) }
        }
    }

    private func row(for container: Container, engine: ContainerEngine) -> some View {
        ItemRow(icon: .symbol("cube", container.state.color), title: container.name) {
            Badge(text: container.state.label, color: container.state.color)
        } detail: {
            Text(container.image).font(.technical).truncationMode(.middle).help(container.image)
            Text([container.status, container.ports].filter { !$0.isEmpty }.joined(separator: " · ")).help(container.ports)
        } trailing: {
            Button("Messages...") {
                selection = state.containers.first { $0.engine == engine }.map { Selection(service: $0, container: container) }
            }
            .accessibilityLabel("Messages : \(container.name)")
        }
        .contextMenu {
            Button("Copier l'identifiant") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(container.shortID, forType: .string)
            }
        }
    }

    private func matches(in inventory: ContainerInventory) -> [Container] {
        let containers = inventory.containers ?? []
        guard !search.isEmpty else { return containers }
        return containers.filter { [$0.name, $0.image, $0.ports, $0.id].contains { $0.localizedStandardContains(search) } }
    }
}

private struct ContainerLogsSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var lines: [ContainerLogLine] = []
    @State private var problem: String?
    @State private var isLoading = true
    let service: ContainerService
    let container: Container

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(container.name).font(.headline)
                    Text("\(ContainerService.maximumLogLines) derniers messages au plus. Les mots de passe et les jetons reconnus sont masqués.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                CopyButton(title: "Copier le contenu", text: lines.map(\.label).joined(separator: "\n")).disabled(lines.isEmpty)
            }
            .padding(16)
            Divider()
            content.loading(isLoading ? Activity(title: "Lecture des messages...") : nil)
            Divider()
            HStack {
                Button("Actualiser", systemImage: "arrow.clockwise") { Task { await load() } }.disabled(isLoading)
                Spacer()
                Button("Fermer") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            .padding(16)
        }
        .frame(width: 820, height: 560)
        .task { await load() }
    }

    @ViewBuilder
    private var content: some View {
        if let problem {
            ContentUnavailableView("Messages indisponibles", systemImage: "exclamationmark.triangle", description: Text(problem))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if lines.isEmpty {
            EmptyStateView(title: "Aucun message", symbol: "text.alignleft")
        } else {
            GeometryReader { geometry in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 3) {
                        ForEach(lines.indices, id: \.self) { index in
                            Text(lines[index].label).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .font(.technical)
                    .padding(16)
                    .frame(minHeight: geometry.size.height, alignment: .top)
                }
                .defaultScrollAnchor(.bottom)
            }
        }
    }

    private func load() async {
        isLoading = true
        defer { isLoading = false }
        do {
            lines = try await service.logs(of: container)
            problem = nil
        } catch is CancellationError {
            return
        } catch {
            problem = error.localizedDescription
        }
    }
}

private extension ContainerLogLine {
    var label: String { [date.map { String($0.prefix(19)).replacing("T", with: " ") }, text].compactMap { $0 }.joined(separator: "  ") }
}

private extension Container.State {
    var color: Color {
        switch self {
        case .running: .safe
        case .paused, .restarting: .caution
        case .dead: .critical
        case .created, .exited, .unknown: .secondary
        }
    }
}
