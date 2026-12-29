import AppKit
import NucleusCore
import SwiftUI

extension ScanModel where Value == [Repository] {
    func scan(_ state: AppState) async {
        let inventory = RepositoryInventory(safety: state.safety)
        await scan(state) { await inventory.scan(progress: $0) }
    }
}

struct RepositoriesView: View {
    private enum Filter: Int {
        case pending
        case clean
        case local

        func matches(_ repository: Repository) -> Bool {
            switch self {
            case .pending: repository.needsAttention || repository.problem != nil
            case .clean: !repository.needsAttention && repository.problem == nil
            case .local: !repository.hasRemote && repository.problem == nil
            }
        }
    }

    private static let terminal = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Terminal")

    @Environment(AppState.self) private var state
    @Environment(ScanModel<[Repository]>.self) private var model
    @State private var filter = Filter.pending.rawValue
    @State private var search = ""

    var body: some View {
        VStack(spacing: 0) {
            SectionHeader(explanation: "Dépôts Git de votre dossier personnel, lus sans rien modifier ni contacter de serveur. Un commit non envoyé n'existe que sur ce Mac.") {
                Button("Relancer l'analyse", systemImage: "arrow.clockwise") { Task { await model.scan(state) } }.disabled(model.isScanning)
            }
            VStack(spacing: 0) {
                if !repositories.isEmpty { FilterTiles(tiles: tiles, selection: $filter) }
                content
            }
            .loading(model.isScanning || !model.hasScanned ? Activity(title: "Recherche des dépôts...", progress: model.progress ?? WorkProgress()) : nil)
        }
        .searchable(text: $search, prompt: "Nom, dossier ou branche")
        .task { if !model.hasScanned { await model.scan(state) } }
    }

    @ViewBuilder
    private var content: some View {
        if repositories.isEmpty, model.hasScanned {
            EmptyStateView(title: "Aucun dépôt Git", symbol: "arrow.triangle.branch", message: "Nucleus cherche dans vos dossiers personnels, avec le Git des outils de développement Apple ou de Homebrew.")
        } else if rows.isEmpty, !search.isEmpty {
            EmptySearchView(search: $search)
        } else if rows.isEmpty, model.hasScanned {
            EmptyStateView(title: "Aucun dépôt dans cette liste", symbol: "checkmark.circle")
        } else {
            List(rows, rowContent: row).listStyle(.inset)
        }
    }

    private var repositories: [Repository] { model.value ?? [] }

    private var tiles: [FilterTile] {
        func count(_ filter: Filter) -> Int { repositories.count(where: filter.matches) }
        return [
            FilterTile(id: Filter.pending.rawValue, title: "À terminer", count: count(.pending), symbol: "pencil.and.outline", color: count(.pending) > 0 ? .caution : .safe),
            FilterTile(id: Filter.clean.rawValue, title: "À jour", count: count(.clean), symbol: "checkmark.circle", color: .safe),
            FilterTile(id: Filter.local.rawValue, title: "Sans dépôt distant", count: count(.local), symbol: "externaldrive"),
        ]
    }

    private var rows: [Repository] {
        let filter = Filter(rawValue: filter) ?? .pending
        return repositories.filter { repository in
            filter.matches(repository)
                && (search.isEmpty || [repository.url.path, repository.branch ?? ""].contains { $0.localizedCaseInsensitiveContains(search) })
        }
    }

    private func row(for repository: Repository) -> some View {
        ItemRow(icon: .symbol("arrow.triangle.branch", repository.needsAttention ? .caution : .brandSoft), title: repository.name) {
            if let branch = repository.branch { Badge(verbatim: branch, color: .brandSoft) }
            if !repository.hasRemote, repository.problem == nil { Badge(text: "Sans dépôt distant", color: .secondary) }
        } detail: {
            if !repository.details.isEmpty { Text(repository.details.joined(separator: " · ")).foregroundStyle(.primary) }
            Text(repository.url.abbreviatedPath).font(.technical).truncationMode(.middle)
        } trailing: {
            if let date = repository.lastCommit { Text(date.formatted(date: .abbreviated, time: .omitted)).font(.caption).foregroundStyle(.secondary) }
            Button("Ouvrir dans le Terminal", systemImage: "terminal") { openTerminal(at: repository.url) }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .help("Ouvrir dans le Terminal")
                .accessibilityLabel("Ouvrir dans le Terminal", of: repository.name)
        }
        .contextMenu { FinderButton(url: repository.url) }
    }

    private func openTerminal(at url: URL) {
        guard let terminal = Self.terminal else { return }
        NSWorkspace.shared.open([url], withApplicationAt: terminal, configuration: NSWorkspace.OpenConfiguration())
    }
}
