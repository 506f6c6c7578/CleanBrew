import NucleusCore
import SwiftUI

struct SpotlightView: View {
    @Environment(AppState.self) private var state
    @Environment(SettingsStore.self) private var settings
    @State private var volumes: [SpotlightVolume] = []
    @State private var isLoading = true
    @State private var pendingVolume: SpotlightVolume?

    private let service = SpotlightService()

    var body: some View {
        VStack(spacing: 0) {
            SectionHeader(explanation: "Si la recherche de macOS oublie des fichiers ou ralentit votre Mac, reconstruisez l'index du disque concerné.") {
                Button("Actualiser", systemImage: "arrow.clockwise") { Task { await load() } }.disabled(isLoading)
            }
            List(volumes, rowContent: row)
                .listStyle(.inset)
                .loading(isLoading && volumes.isEmpty ? Activity(title: "Lecture des index...") : nil)
        }
        .task { await load() }
        .confirmationDialog(
            "Reconstruire l'index de \(pendingVolume?.name ?? "") ?",
            isPresented: Binding { pendingVolume != nil } set: { if !$0 { pendingVolume = nil } },
            presenting: pendingVolume
        ) { volume in
            Button(settings.isDryRun ? "Simuler" : "Reconstruire") { Task { await rebuild(volume) } }
            Button("Annuler", role: .cancel) {}
        } message: { _ in
            Text("Vos fichiers ne sont pas modifiés. La recherche sera incomplète et votre Mac plus sollicité le temps de la reconstruction, qui peut durer plusieurs heures.")
        }
    }

    private func row(for volume: SpotlightVolume) -> some View {
        ItemRow(icon: .symbol(volume.isStartupVolume ? "internaldrive" : "externaldrive"), title: volume.name) {
            Badge(text: volume.indexing.label, color: volume.indexing.color)
        } detail: {
            Text(volume.path).font(.technical).truncationMode(.middle)
        } trailing: {
            Button("Reconstruire...") { pendingVolume = volume }
                .disabled(volume.indexing != .enabled || state.isBusy)
                .accessibilityLabel("Reconstruire...", of: volume.name)
        }
    }

    private func load() async {
        isLoading = true
        defer { isLoading = false }
        do {
            volumes = try await service.volumes()
        } catch is CancellationError {
            return
        } catch {
            state.report(error, title: "Spotlight indisponible")
        }
    }

    private func rebuild(_ volume: SpotlightVolume) async {
        let isRebuilding = await state.performOrSimulate(
            .spotlight, volume.name,
            title: "Demande de reconstruction...",
            simulation: "L'index de \(volume.name) serait effacé, puis reconstruit par macOS."
        ) { try await service.rebuildIndex(of: volume) }
        if isRebuilding {
            state.alert = AlertContent(
                title: "Reconstruction lancée",
                message: "macOS indexe à nouveau \(volume.name) en arrière-plan. Vous pouvez continuer à utiliser votre Mac."
            )
        }
        await load()
    }
}

private extension SpotlightVolume.Indexing {
    var label: LocalizedStringResource {
        switch self {
        case .enabled: "Indexé"
        case .disabled: "Indexation désactivée"
        case .unknown: "État inconnu"
        }
    }

    var color: Color {
        switch self {
        case .enabled: .safe
        case .disabled: .secondary
        case .unknown: .caution
        }
    }
}
