import NucleusCore
import SwiftUI

struct HistoryView: View {
    @Environment(AppState.self) private var state
    @State private var entries: [JournalEntry] = []
    @State private var search = ""
    @State private var isConfirmingCleanup = false

    var body: some View {
        content
            .searchable(text: $search, prompt: "Application ou chemin")
            .toolbar {
                ToolbarItem {
                    Button("Nettoyer l'historique", systemImage: "trash") { isConfirmingCleanup = true }
                        .help("Retirer les opérations qui ne peuvent plus être restaurées")
                        .disabled(entries.allSatisfy(\.isRestorable) || state.isBusy)
                }
            }
            .confirmationDialog("Nettoyer l'historique ?", isPresented: $isConfirmingCleanup) {
                Button("Nettoyer", role: .destructive) { Task { await removeFinishedEntries() } }
                Button("Annuler", role: .cancel) {}
            } message: {
                Text("Seules les opérations encore restaurables resteront dans la liste. Aucun fichier ne sera supprimé.")
            }
            .task { await load() }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                Task { await load() }
            }
    }

    @ViewBuilder
    private var content: some View {
        if filteredEntries.isEmpty, !search.isEmpty {
            EmptySearchView(search: $search)
        } else if filteredEntries.isEmpty {
            EmptyStateView(
                title: "Aucune opération",
                symbol: "clock.arrow.circlepath",
                message: "Vos suppressions apparaîtront ici et pourront être restaurées."
            )
        } else {
            List(filteredEntries) { row(for: $0) }.listStyle(.inset)
        }
    }

    private func row(for entry: JournalEntry) -> some View {
        ItemRow(icon: .symbol(entry.status.symbol, entry.status.color), title: entry.origin) {
            Badge(text: entry.status.label, color: entry.status.color)
        } detail: {
            Text(URL(filePath: entry.sourcePath).abbreviatedPath)
                .font(.technical)
                .truncationMode(.middle)
                .help(entry.sourcePath)
            if let detail = entry.detail {
                Text(detail).foregroundStyle(.tertiary).lineLimit(nil).textSelection(.enabled)
            }
        } trailing: {
            Text(entry.date.formatted(date: .abbreviated, time: .shortened))
                .font(.caption)
                .foregroundStyle(.secondary)
            if entry.isRestorable {
                Button("Restaurer") { Task { await restore(entry) } }
                    .disabled(state.isCleaning)
                    .accessibilityLabel("Restaurer", of: URL(filePath: entry.sourcePath).lastPathComponent)
            }
        }
        .contextMenu {
            if let trashPath = entry.trashPath, entry.isRestorable {
                Button("Afficher dans la Corbeille") {
                    NSWorkspace.shared.activateFileViewerSelecting([URL(filePath: trashPath)])
                }
            }
        }
    }

    private var filteredEntries: [JournalEntry] {
        guard !search.isEmpty else { return entries }
        return entries.filter {
            $0.origin.localizedCaseInsensitiveContains(search) || $0.sourcePath.localizedCaseInsensitiveContains(search)
        }
    }

    private func restore(_ entry: JournalEntry) async {
        await state.restore(entry)
        await load()
    }

    private func load() async {
        entries = await state.journal.currentEntries()
    }

    private func removeFinishedEntries() async {
        do { try await state.journal.removeFinishedEntries() } catch { state.report(error) }
        await load()
    }
}

private extension JournalEntry.Status {
    var label: LocalizedStringResource {
        switch self {
        case .trashed: "Dans la Corbeille"
        case .removedFromTrash: "Retiré de la Corbeille"
        case .restored: "Restauré"
        case .uninstalledByHomebrew: "Désinstallé par Homebrew"
        case .failed: "Échec"
        }
    }

    var symbol: String {
        switch self {
        case .trashed: "trash"
        case .removedFromTrash: "trash.slash"
        case .restored: "arrow.uturn.backward"
        case .uninstalledByHomebrew: "shippingbox"
        case .failed: "exclamationmark.triangle"
        }
    }

    var color: Color {
        switch self {
        case .trashed: .brandSoft
        case .removedFromTrash: .secondary
        case .restored: .safe
        case .uninstalledByHomebrew: .caution
        case .failed: .critical
        }
    }
}
