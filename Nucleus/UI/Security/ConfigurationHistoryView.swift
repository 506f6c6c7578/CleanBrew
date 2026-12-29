import NucleusCore
import SwiftUI

struct ConfigurationHistoryView: View {
    @Environment(AppState.self) private var state
    @Environment(SettingsStore.self) private var settings
    @State private var changes: [ConfigurationChange] = []
    @State private var pendingUndo: ConfigurationChange?

    var body: some View {
        content
            .task { await load() }
            .confirmationDialog(
                "Annuler cette modification ?",
                isPresented: Binding { pendingUndo != nil } set: { if !$0 { pendingUndo = nil } },
                presenting: pendingUndo
            ) { change in
                Button(settings.isDryRun ? "Simuler" : "Annuler la modification") { Task { await undo(change) } }
                Button("Conserver", role: .cancel) {}
            } message: { change in
                Text("Le contenu enregistré avant cette modification sera remis dans \(change.path).")
            }
    }

    @ViewBuilder
    private var content: some View {
        if changes.isEmpty {
            EmptyStateView(
                title: "Aucune modification système",
                symbol: "slider.horizontal.3",
                message: "Les changements du fichier hosts, des agents de démarrage et du PATH apparaîtront ici et pourront être annulés."
            )
        } else {
            List(changes, rowContent: row).listStyle(.inset)
        }
    }

    private func row(for change: ConfigurationChange) -> some View {
        ItemRow(icon: .symbol(change.target.symbol, change.isUndone ? .secondary : .brandSoft), title: String(localized: change.target.title)) {
            if change.isUndone { Badge(text: "Annulée", color: .secondary) }
        } detail: {
            Text(change.detail)
            Text(URL(filePath: change.path).abbreviatedPath).font(.technical).foregroundStyle(.tertiary).truncationMode(.middle)
        } trailing: {
            Text(change.date.formatted(date: .abbreviated, time: .shortened)).font(.caption).foregroundStyle(.secondary)
            if !change.isUndone {
                Button("Annuler...") { pendingUndo = change }
                    .disabled(state.isBusy)
                    .accessibilityLabel("Annuler...", of: change.detail)
            }
        }
    }

    private func undo(_ change: ConfigurationChange) async {
        await state.performOrSimulate(
            .restore, change.path, title: "Annulation en cours...", simulation: "Le contenu précédent de \(change.path) serait remis."
        ) {
            try await state.configuration.undo(change, dryRun: false)
        }
        await load()
    }

    private func load() async {
        changes = await state.configuration.changes()
    }
}

private extension ConfigurationChange.Target {
    var title: LocalizedStringResource {
        switch self {
        case .hosts: "Fichier hosts"
        case .launchAgent: "Agent de démarrage"
        case .shellProfile: "Configuration du terminal"
        }
    }

    var symbol: String {
        switch self {
        case .hosts: "list.bullet.rectangle"
        case .launchAgent: "power"
        case .shellProfile: "terminal"
        }
    }
}
