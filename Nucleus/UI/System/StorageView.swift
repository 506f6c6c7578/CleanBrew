import NucleusCore
import SwiftUI

struct StorageView: View {
    private enum Tab: String, CaseIterable, Identifiable {
        case applications = "Applications"
        case development = "Développement"

        var id: Self { self }
    }

    @Environment(AppState.self) private var state
    @Environment(CachesModel.self) private var caches
    @Environment(DeveloperCachesModel.self) private var developerCaches
    @AppStorage("storageTab") private var tab = Tab.applications

    var body: some View {
        VStack(spacing: 0) {
            SectionBar(tabs: Tab.allCases, selection: $tab, title: \.rawValue) {
                Button("Relancer l'analyse", systemImage: "arrow.clockwise") { Task { await rescan() } }
                    .disabled(caches.cleanup.isScanning || developerCaches.cleanup.isScanning || state.isCleaning)
            }
            Group {
                switch tab {
                case .applications: CachesView()
                case .development: DeveloperCachesView()
                }
            }
            .slides(along: .horizontal, position: tab.position)
        }
    }

    private func rescan() async {
        switch tab {
        case .applications: await caches.scan(state)
        case .development: await developerCaches.scan(state)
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

private struct DeveloperCachesView: View {
    @Environment(AppState.self) private var state
    @Environment(DeveloperCachesModel.self) private var model

    var body: some View {
        VStack(spacing: 0) {
            CleanupList(
                model: model.cleanup,
                explanation: "Caches que vos outils savent recréer. Vos projets, dépôts Git et archives Xcode ne sont jamais proposés.",
                emptyTitle: "Aucun cache de développement",
                confirmation: "Les caches sélectionnés iront dans la Corbeille. Fermez d'abord les compilations en cours.",
                scan: { await model.scan(state) },
                clean: { await model.clean(state) }
            ) {
                ForEach(model.cleanup.items) { item in
                    CleanupRow(item: item, model: model.cleanup, title: item.cache.title) {
                        Text("~/\(item.cache.rawValue)").font(.technical)
                        Text(item.cache.consequence)
                    }
                }
            }
            DockerPanel()
            if state.console.isRunning || !state.console.lines.isEmpty { ConsoleView(console: state.console) }
        }
    }
}

private struct DockerPanel: View {
    @Environment(AppState.self) private var state
    @Environment(SettingsStore.self) private var settings
    @State private var usage: [DockerUsage] = []
    @State private var pendingResource: DockerResource?

    var body: some View {
        VStack(spacing: 0) {
            if !usage.isEmpty {
                Divider()
                HStack(alignment: .top, spacing: 20) {
                    Label("Docker", systemImage: "cube.box").font(.headline)
                    ForEach(usage, content: column)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
        }
        .task(id: state.console.isRunning) {
            guard !state.console.isRunning else { return }
            usage = await state.docker.usage() ?? []
        }
        .confirmationDialog(
            "Supprimer : \(pendingResource?.title ?? "") ?",
            isPresented: Binding { pendingResource != nil } set: { if !$0 { pendingResource = nil } },
            presenting: pendingResource
        ) { resource in
            Button(settings.isDryRun ? "Simuler" : "Supprimer définitivement", role: .destructive) { state.prune(resource) }
            Button("Annuler", role: .cancel) {}
        } message: { _ in
            Text("Docker supprime sans passer par la Corbeille ce qu'aucun conteneur n'utilise. Vos images locales non publiées devront être reconstruites.")
        }
    }

    private func column(_ item: DockerUsage) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(item.resource.title).fontWeight(.medium)
            Text("\(item.size), dont \(item.reclaimable) récupérables").font(.caption).foregroundStyle(.secondary)
            if item.resource.pruneArguments != nil {
                Button("Nettoyer...") { pendingResource = item.resource }.controlSize(.small).disabled(state.isBusy)
            } else {
                Text("Peut contenir vos données, à gérer dans Docker").font(.caption).foregroundStyle(.tertiary)
            }
        }
    }
}
