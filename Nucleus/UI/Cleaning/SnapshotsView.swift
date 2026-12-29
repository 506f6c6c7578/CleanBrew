import NucleusCore
import SwiftUI

struct SnapshotsView: View {
    @Environment(AppState.self) private var state
    @Environment(SettingsStore.self) private var settings
    @State private var pendingDeletion: [TimeMachineSnapshot] = []
    let model: SnapshotsModel

    var body: some View {
        content
            .loading(model.isLoading ? Activity(title: "Lecture des instantanés...") : nil)
            .task { await model.load(state) }
            .confirmationDialog(
                pendingDeletion.count > 1 ? "Supprimer \(pendingDeletion.count) instantanés ?" : "Supprimer cet instantané ?",
                isPresented: Binding { !pendingDeletion.isEmpty } set: { if !$0 { pendingDeletion = [] } },
                presenting: pendingDeletion
            ) { snapshots in
                Button(settings.isDryRun ? "Simuler" : "Supprimer définitivement", role: .destructive) {
                    Task { await model.delete(snapshots, state) }
                }
                Button("Annuler", role: .cancel) {}
            } message: { _ in
                Text("Cette suppression est définitive : vous ne pourrez plus retrouver un fichier tel qu'il était à cette date sans votre disque Time Machine. Les sauvegardes de ce disque ne changent pas.")
            }
    }

    @ViewBuilder
    private var content: some View {
        if model.snapshots.isEmpty, !model.isLoading {
            EmptyStateView(
                title: "Aucun instantané Time Machine",
                symbol: "clock.arrow.trianglehead.counterclockwise.rotate.90",
                message: "Time Machine n'occupe pas d'espace caché sur ce Mac."
            )
        } else {
            List {
                if !model.snapshots.isEmpty {
                    ListExplanation(text: explanation)
                    Section {
                        ForEach(model.snapshots, content: row)
                    } header: {
                        HStack {
                            Text("\(model.snapshots.count) instantanés")
                            Spacer()
                            Button("Tout supprimer...") { pendingDeletion = model.snapshots }
                                .controlSize(.small)
                                .disabled(state.isBusy)
                        }
                    }
                }
            }
            .listStyle(.inset)
        }
    }

    private var explanation: LocalizedStringResource {
        guard let purgeable = model.capacity?.purgeable, purgeable > 0 else {
            return "Copies que Time Machine garde sur ce Mac entre deux sauvegardes. macOS les efface seul quand la place manque : supprimez-les si vous avez besoin d'espace tout de suite."
        }
        return "Copies que Time Machine garde sur ce Mac entre deux sauvegardes. macOS les efface seul quand la place manque : supprimez-les si vous avez besoin d'espace tout de suite. Environ \(purgeable.formatted(.byteCount(style: .file))) sont purgeables sur ce disque, instantanés et autres fichiers compris."
    }

    private func row(for snapshot: TimeMachineSnapshot) -> some View {
        HStack(spacing: 12) {
            SymbolTile(symbol: "clock")
            Text(snapshot.date.formatted(date: .complete, time: .shortened))
            Spacer(minLength: 8)
            Button("Supprimer", systemImage: "trash") { pendingDeletion = [snapshot] }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .disabled(state.isBusy)
                .accessibilityLabel("Supprimer", of: snapshot.date.formatted(date: .complete, time: .shortened))
        }
        .lineLimit(1)
        .padding(.vertical, 3)
    }
}
