import NucleusCore
import ServiceManagement
import SwiftUI

struct LaunchItemsView: View {
    @Environment(AppState.self) private var state
    @Environment(SettingsStore.self) private var settings
    @Environment(LaunchItemsModel.self) private var model
    @State private var pendingRemoval: LaunchItem?
    @State private var detailedItem: LaunchItem?

    var body: some View {
        VStack(spacing: 0) {
            SectionHeader(explanation: "Programmes lancés automatiquement en arrière-plan. Désactivez-les ici sans désinstaller l'app.") {
                Button("Ouverture à la connexion...") { SMAppService.openSystemSettingsLoginItems() }
                    .help("Les apps ouvertes à la connexion se gèrent dans les Réglages Système")
            }
            if model.items.isEmpty, !model.isLoading {
                EmptyStateView(title: "Aucun agent tiers", symbol: "power", message: "Rien ne se lance en arrière-plan.")
            } else {
                list
            }
        }
        .loading(model.isLoading && model.items.isEmpty ? Activity(title: "Lecture des agents...") : nil)
        .task(id: state.newLaunchItems) { await model.load(state) }
        .onDisappear { state.highlightedLaunchItem = nil }
        .sheet(item: $detailedItem) { LaunchItemDetailView(item: $0) }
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

    private var list: some View {
        ScrollViewReader { proxy in
            List {
                ForEach(model.items) { item in
                    row(for: item).listRowBackground(highlight(of: item))
                }
            }
            .listStyle(.inset)
            .animates(highlightedID)
            .task(id: highlightedID) {
                if let highlightedID { proxy.scrollTo(highlightedID, anchor: .center) }
            }
        }
    }

    private var highlightedID: LaunchItem.ID? {
        model.items.first { $0.id == state.highlightedLaunchItem }?.id
    }

    private func highlight(of item: LaunchItem) -> some View {
        RoundedRectangle(cornerRadius: 8)
            .fill(.brand.opacity(item.id == highlightedID ? 0.16 : 0))
            .padding(.horizontal, 8)
    }

    private func row(for item: LaunchItem) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(item.label).fontWeight(.medium)
                    Badge(text: item.domain.label, color: item.domain == .daemon ? .brandSoft : .secondary)
                    if state.newLaunchItems.contains(item.id) { Badge(text: "Nouveau", color: .brand) }
                    if item.isProgramMissing { Badge(text: "Programme introuvable", color: .critical) }
                    if item.hasUntrustedProgram, let trust = item.signature?.trust {
                        Badge(text: trust.label, color: trust.color)
                    }
                }
                Text([item.ownerName ?? String(localized: "Propriétaire inconnu"), item.publisher].compactMap { $0 }.joined(separator: " · "))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                if let command = item.displayedCommand {
                    Text(command).help(command).font(.technical).foregroundStyle(.tertiary).lineLimit(1).truncationMode(.middle)
                }
            }
            Spacer(minLength: 8)
            if model.pendingID == item.id { ProgressView().controlSize(.small) }
            Toggle("Actif", isOn: Binding { item.isEnabled } set: { isEnabled in
                Task { await model.setEnabled(isEnabled, item, state) }
            })
            .toggleStyle(.switch)
            .tint(.brand)
            .labelsHidden()
            .disabled(isBusy || settings.isDryRun)
            Button("Détails", systemImage: "info.circle") { detailedItem = item }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .help("Voir quand il se lance et le contenu de son fichier")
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

    private func removalWarning(for item: LaunchItem) -> LocalizedStringResource {
        guard let owner = item.ownerName else { return "L'agent sera arrêté, puis son fichier ira dans la Corbeille." }
        return "\(owner) utilise cet agent et peut cesser de fonctionner correctement. Le désactiver suffit souvent."
    }
}

extension LaunchItem {
    var publisher: String? {
        guard !delegatesToAppleTool else { return String(localized: "Commande lancée par un outil d'Apple, contenu non vérifié") }
        return hasUntrustedProgram ? nil : signature?.authority
    }

    fileprivate var displayedCommand: String? {
        program.map { delegatesToAppleTool ? ([$0] + arguments).joined(separator: " ") : $0 }
    }
}
