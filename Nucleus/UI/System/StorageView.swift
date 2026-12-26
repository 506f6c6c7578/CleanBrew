import NucleusCore
import SwiftUI

enum StorageTab: String, CaseIterable, Identifiable {
    case applications
    case development
    case projects
    case largeFiles
    case simulators
    case snapshots

    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .applications: "Applications"
        case .development: "Développement"
        case .projects: "Projets"
        case .largeFiles: "Gros fichiers"
        case .simulators: "Simulateurs"
        case .snapshots: "Time Machine"
        }
    }
}

struct StorageView: View {
    @Environment(AppState.self) private var state
    @Environment(CachesModel.self) private var caches
    @Environment(DeveloperCachesModel.self) private var developerCaches
    @Environment(ProjectArtifactsModel.self) private var projects
    @Environment(LargeFilesModel.self) private var largeFiles
    @State private var simulators = SimulatorsModel()
    @State private var snapshots = SnapshotsModel()

    var body: some View {
        VStack(spacing: 0) {
            SectionBar(tabs: state.storageTabs, selection: Binding { tab } set: { state.settings.storageTab = $0 }, title: \.title) {
                Button("Relancer l'analyse", systemImage: "arrow.clockwise") { Task { await rescan() } }
                    .disabled(isScanning || state.isCleaning)
            }
            Group {
                switch tab {
                case .applications: CachesView()
                case .development: DeveloperCachesView()
                case .projects: ProjectArtifactsView()
                case .largeFiles: LargeFilesView()
                case .simulators: SimulatorsView(model: simulators)
                case .snapshots: SnapshotsView(model: snapshots)
                }
            }
            .slides(along: .horizontal, position: tab.position)
        }
    }

    private var tab: StorageTab {
        state.storageTabs.contains(state.settings.storageTab) ? state.settings.storageTab : .applications
    }

    private var isScanning: Bool {
        caches.cleanup.isScanning || developerCaches.cleanup.isScanning || projects.cleanup.isScanning
            || largeFiles.cleanup.isScanning || simulators.isLoading || snapshots.isLoading
    }

    private func rescan() async {
        switch tab {
        case .applications: await caches.scan(state)
        case .development: await developerCaches.scan(state)
        case .projects: await projects.scan(state)
        case .largeFiles: await largeFiles.scan(state)
        case .simulators: await simulators.load(state)
        case .snapshots: await snapshots.load(state)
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
                    Text(item.users.isEmpty ? String(localized: "Outil ou application inconnue") : item.users.map(\.displayName).joined(separator: ", "))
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
                    CleanupRow(item: item, model: model.cleanup, title: String(localized: item.cache.title)) {
                        Text(verbatim: "~/\(item.cache.rawValue)").font(.technical)
                        Text(item.cache.consequence)
                    }
                }
            }
            DockerPanel()
            if state.console.isRunning || !state.console.lines.isEmpty { ConsoleView(console: state.console) }
        }
    }
}

private struct ProjectArtifactsView: View {
    @Environment(AppState.self) private var state
    @Environment(ProjectArtifactsModel.self) private var model

    var body: some View {
        VStack(spacing: 0) {
            if !model.unreadableFolders.isEmpty { UnreadableFoldersNotice(folders: model.unreadableFolders) }
            CleanupList(
                model: model.cleanup,
                explanation: "Dossiers que vos outils recréent à partir du fichier de verrouillage du projet. Ceux que Git suit ne sont jamais proposés.",
                emptyTitle: "Aucune dépendance à nettoyer",
                confirmation: "Les dossiers sélectionnés iront dans la Corbeille. Il faudra réinstaller les dépendances ou recompiler avant de reprendre ces projets. Arrêtez d'abord ceux qui sont en cours d'exécution.",
                scan: { await model.scan(state) },
                clean: { await model.clean(state) }
            ) {
                ForEach(model.cleanup.items) { item in
                    CleanupRow(item: item, model: model.cleanup, title: item.projectName) {
                        Text((item.file.url.path as NSString).abbreviatingWithTildeInPath)
                            .font(.technical)
                            .truncationMode(.middle)
                        Text(detail(of: item))
                    }
                }
            }
        }
    }

    private func detail(of item: ProjectArtifactItem) -> String {
        let activity = item.lastActivity.map { String(localized: "projet modifié le \($0.formatted(date: .abbreviated, time: .omitted))") }
        return [String(localized: item.artifact.title), activity].compactMap { $0 }.joined(separator: " · ")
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
            "Supprimer : \(pendingResource.map { String(localized: $0.title) } ?? "") ?",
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
