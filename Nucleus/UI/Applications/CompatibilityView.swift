import NucleusCore
import SwiftUI

extension ScanModel where Value == [SoftwareArchitecture] {
    func scan(_ state: AppState) async {
        await scan(state) { progress in
            await state.loadIfNeeded()
            return await ArchitectureInventory().scan(applications: state.catalog.applications, progress: progress)
        }
    }
}

struct CompatibilityView: View {
    private enum Filter: Int, CaseIterable {
        case intel
        case universal
        case native

        func matches(_ software: SoftwareArchitecture) -> Bool {
            switch self {
            case .intel: software.support.needsUpdate
            case .universal: software.support == .universal
            case .native: software.support == .native
            }
        }
    }

    @Environment(AppState.self) private var state
    @Environment(ScanModel<[SoftwareArchitecture]>.self) private var model
    @State private var filter = Filter.intel.rawValue
    @State private var search = ""
    @State private var isRosettaInstalled = false

    var body: some View {
        VStack(spacing: 0) {
            SectionHeader(explanation: "Rosetta ouvre la plupart des logiciels Intel jusqu'à macOS 27. Ensuite, seuls certains anciens jeux fonctionneront : mettez les autres à jour ou remplacez-les.") {
                Badge(text: isRosettaInstalled ? "Rosetta installé" : "Rosetta non installé", color: .secondary)
                Button("Relancer l'analyse", systemImage: "arrow.clockwise") { Task { await load() } }.disabled(model.isScanning)
            }
            VStack(spacing: 0) {
                FilterTiles(tiles: tiles, selection: $filter)
                content
            }
            .loading(model.isScanning || !model.hasScanned ? Activity(title: "Analyse des logiciels...", progress: model.progress ?? WorkProgress()) : nil)
        }
        .searchable(text: $search, prompt: "Nom ou chemin")
        .task { if model.hasScanned { await readRosetta() } else { await load() } }
    }

    @ViewBuilder
    private var content: some View {
        if rows.isEmpty, !search.isEmpty {
            EmptySearchView(search: $search)
        } else if rows.isEmpty, model.hasScanned {
            EmptyStateView(title: "Aucun logiciel dans cette liste", symbol: "checkmark.circle", message: filter == Filter.intel.rawValue ? "Tous vos logiciels sont prévus pour Apple Silicon." : nil)
        } else {
            List(rows, rowContent: row).listStyle(.inset)
        }
    }

    private var software: [SoftwareArchitecture] { model.value ?? [] }

    private var tiles: [FilterTile] {
        func count(_ filter: Filter) -> Int { software.count(where: filter.matches) }
        return [
            FilterTile(id: Filter.intel.rawValue, title: "Intel uniquement", count: count(.intel), symbol: "exclamationmark.triangle", color: count(.intel) > 0 ? .caution : .safe),
            FilterTile(id: Filter.universal.rawValue, title: "Universels", count: count(.universal), symbol: "circle.lefthalf.filled"),
            FilterTile(id: Filter.native.rawValue, title: "Apple Silicon", count: count(.native), symbol: "checkmark.seal", color: .safe),
        ]
    }

    private var rows: [SoftwareArchitecture] {
        let filter = Filter(rawValue: filter) ?? .intel
        return software.filter { item in
            filter.matches(item) && (search.isEmpty || [item.name, item.url.path].contains { $0.localizedCaseInsensitiveContains(search) })
        }
    }

    private func row(for item: SoftwareArchitecture) -> some View {
        ItemRow(icon: [.command, .helper].contains(item.kind) ? .symbol("terminal") : .file(item.url), title: item.name) {
            Badge(text: item.kind.label, color: .secondary)
            if item.support.needsUpdate { Badge(text: item.support.label, color: item.support == .obsolete ? .critical : .caution) }
        } detail: {
            Text(item.url.abbreviatedPath).font(.technical).truncationMode(.middle).textSelection(.enabled)
        } trailing: {
            if item.support.needsUpdate, let app = state.applications.first(where: { $0.id == item.id }) {
                Button("Désinstaller...") { state.review(app, isRemoved: false) }
                    .controlSize(.small)
                    .accessibilityLabel("Désinstaller...", of: item.name)
            }
        }
        .contextMenu { FinderButton(url: item.url) }
    }

    private func load() async {
        await readRosetta()
        await model.scan(state)
    }

    private func readRosetta() async { isRosettaInstalled = await Self.readRosetta() }

    private nonisolated static func readRosetta() async -> Bool { ArchitectureInventory().isRosettaInstalled }
}
