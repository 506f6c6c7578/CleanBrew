import CleanBrewCore
import SwiftUI

struct MaintenanceView: View {
    private enum Tab: String, CaseIterable, Identifiable {
        case orphans = "Orphelins"
        case launchItems = "Démarrage"
        case caches = "Caches"

        var id: Self { self }
    }

    @Environment(AppState.self) private var state
    @Environment(OrphansModel.self) private var orphans
    @Environment(CachesModel.self) private var caches
    @Environment(LaunchItemsModel.self) private var launchItems
    @AppStorage("maintenanceTab") private var tab = Tab.orphans

    var body: some View {
        VStack(spacing: 0) {
            SectionBar(tabs: Tab.allCases, selection: $tab, title: \.rawValue) {
                Button("Relancer l'analyse", systemImage: "arrow.clockwise") { Task { await rescan() } }
                    .disabled(isScanning || state.isCleaning)
            }
            switch tab {
            case .orphans: OrphansView()
            case .launchItems: LaunchItemsView()
            case .caches: CachesView()
            }
        }
    }

    private var isScanning: Bool {
        orphans.cleanup.isScanning || caches.cleanup.isScanning || launchItems.isLoading
    }

    private func rescan() async {
        switch tab {
        case .orphans: await orphans.scan(state)
        case .launchItems: await launchItems.load(state)
        case .caches: await caches.scan(state)
        }
    }
}

private struct OrphansView: View {
    @Environment(AppState.self) private var state
    @Environment(OrphansModel.self) private var model

    var body: some View {
        CleanupList(
            model: model.cleanup,
            explanation: "Aucune application installée ne revendique ces fichiers. Rien n'est coché d'avance : vérifiez avant de supprimer.",
            emptyTitle: "Aucun dossier orphelin",
            confirmation: "Les éléments sélectionnés iront dans la Corbeille et pourront être restaurés depuis l'historique.",
            scan: { await model.scan(state) },
            clean: { await model.clean(state) }
        ) {
            ScoredSections(model: model.cleanup) { item in
                Text([item.locationName, item.doubt?.explanation].compactMap { $0 }.joined(separator: " · "))
            }
        }
    }
}

private struct CachesView: View {
    @Environment(AppState.self) private var state
    @Environment(CachesModel.self) private var model

    var body: some View {
        CleanupList(
            model: model.cleanup,
            explanation: "Les applications recréent leurs caches. Celui d'une application identifiée et ouverte est conservé.",
            emptyTitle: "Aucun cache",
            confirmation: "Les caches sélectionnés iront dans la Corbeille. Certaines applications seront plus lentes au prochain lancement.",
            scan: { await model.scan(state) },
            clean: { await model.clean(state) }
        ) {
            ForEach(model.cleanup.items) { item in
                CleanupRow(item: item, model: model.cleanup) {
                    Text(item.users.isEmpty ? "Outil ou application inconnue" : item.users.map(\.displayName).joined(separator: ", "))
                }
            }
        }
    }
}

private struct CleanupList<Item: CleanupItem, Rows: View>: View {
    let model: CleanupModel<Item>
    let explanation: String
    let emptyTitle: String
    let confirmation: String
    let scan: () async -> Void
    let clean: () async -> Void
    @ViewBuilder let rows: Rows

    var body: some View {
        VStack(spacing: 0) {
            Group {
                if model.items.isEmpty, !isScanning {
                    EmptyStateView(title: emptyTitle, symbol: "checkmark.circle", message: "Tout est déjà propre.")
                } else {
                    List {
                        if !model.items.isEmpty { ListExplanation(text: explanation) }
                        rows
                    }
                    .listStyle(.inset)
                }
            }
            .loading(isScanning ? Activity(title: "Analyse en cours...") : nil)
            if !model.items.isEmpty || !model.outcomes.isEmpty {
                CleanupBar(model: model, title: "Mettre à la Corbeille", confirmation: confirmation, action: clean)
            }
        }
        .task { if !model.hasScanned { await scan() } }
    }

    private var isScanning: Bool { model.isScanning || !model.hasScanned }
}

private extension OrphanItem.Doubt {
    var explanation: String {
        switch self {
        case let .vendorInstalled(name): "Même éditeur que \(name), encore installée"
        case let .recentlyModified(date): "Modifié le \(date.formatted(date: .abbreviated, time: .omitted))"
        }
    }
}
