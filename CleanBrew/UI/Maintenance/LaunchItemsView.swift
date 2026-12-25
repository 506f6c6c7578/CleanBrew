import CleanBrewCore
import SwiftUI

struct LaunchItemsView: View {
    @Environment(AppState.self) private var state
    @Environment(SettingsStore.self) private var settings
    @Environment(LaunchItemsModel.self) private var model
    @State private var pendingRemoval: LaunchItem?

    var body: some View {
        Group {
            if model.items.isEmpty, !model.isLoading {
                EmptyStateView(title: "Aucun agent tiers", symbol: "power", message: "Rien ne se lance en arrière-plan.")
            } else {
                List {
                    if !model.items.isEmpty {
                        ListExplanation(text: "Programmes lancés automatiquement en arrière-plan. Désactivez-les ici sans désinstaller l'app.")
                    }
                    ForEach(model.items) { row(for: $0) }
                }
                .listStyle(.inset)
            }
        }
        .loading(model.isLoading && model.items.isEmpty ? Activity(title: "Lecture des agents...") : nil)
        .task { await model.load(state) }
        .confirmationDialog(
            "Supprimer cet agent ?",
            isPresented: Binding { pendingRemoval != nil } set: { if !$0 { pendingRemoval = nil } },
            presenting: pendingRemoval
        ) { item in
            Button(settings.isDryRun ? "Simuler" : "Mettre à la Corbeille", role: .destructive) {
                Task { await model.remove(item, state) }
            }
            Button("Annuler", role: .cancel) {}
        } message: { item in
            Text(removalWarning(for: item))
        }
    }

    private func row(for item: LaunchItem) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(item.label).fontWeight(.medium)
                    Badge(text: item.domain.label, color: item.domain == .daemon ? .purple : .secondary)
                    if item.isProgramMissing { Badge(text: "Programme introuvable", color: .red) }
                }
                Text(item.ownerName ?? "Propriétaire inconnu").font(.caption).foregroundStyle(.secondary)
                if let program = item.program {
                    Text(program).font(.caption).foregroundStyle(.tertiary).lineLimit(1).truncationMode(.middle)
                }
            }
            Spacer(minLength: 8)
            if model.pendingID == item.id { ProgressView().controlSize(.small) }
            Toggle("Actif", isOn: Binding { item.isEnabled } set: { isEnabled in
                Task { await model.setEnabled(isEnabled, item, state) }
            })
            .toggleStyle(.switch)
            .labelsHidden()
            .disabled(isBusy || settings.isDryRun)
            Button("Supprimer", systemImage: "trash") { pendingRemoval = item }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .disabled(isBusy)
        }
        .padding(.vertical, 4)
        .contextMenu {
            Button("Afficher dans le Finder") {
                NSWorkspace.shared.activateFileViewerSelecting([item.file.url])
            }
        }
    }

    private var isBusy: Bool { model.pendingID != nil || state.isCleaning }

    private func removalWarning(for item: LaunchItem) -> String {
        guard let owner = item.ownerName else { return "L'agent sera arrêté, puis son fichier ira dans la Corbeille." }
        return "\(owner) utilise cet agent et peut cesser de fonctionner correctement. Le désactiver suffit souvent."
    }
}
