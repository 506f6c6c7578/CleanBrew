import NucleusCore
import SwiftUI

enum EnvironmentTab: String, CaseIterable, Identifiable {
    case path
    case variables

    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .path: "PATH"
        case .variables: "Variables"
        }
    }
}

struct EnvironmentView: View {
    @Environment(AppState.self) private var state
    @Environment(SettingsStore.self) private var settings
    @State private var report: EnvironmentReport?
    @State private var isLoading = true
    @State private var search = ""
    @State private var pendingRemoval: PathEntry?

    var body: some View {
        @Bindable var state = state

        VStack(spacing: 0) {
            SectionBar(tabs: EnvironmentTab.allCases, selection: $state.environmentTab, title: \.title) {
                Button("Actualiser", systemImage: "arrow.clockwise") { Task { await load() } }.disabled(isLoading)
            }
            Group {
                switch state.environmentTab {
                case .path: path
                case .variables: variables
                }
            }
            .slides(along: .horizontal, position: state.environmentTab.position)
            .loading(isLoading && report == nil ? Activity(title: "Lecture de votre terminal...") : nil)
        }
        .searchable(text: $search, prompt: "Chemin ou variable")
        .task { await load() }
        .confirmationDialog(
            "Retirer ce dossier du PATH ?",
            isPresented: Binding { pendingRemoval != nil } set: { if !$0 { pendingRemoval = nil } },
            presenting: pendingRemoval
        ) { entry in
            Button(settings.isDryRun ? "Simuler" : "Retirer", role: .destructive) { Task { await remove(entry) } }
            Button("Annuler", role: .cancel) {}
        } message: { entry in
            Text("Cette ligne sera supprimée de \(entry.originLabel ?? "") :\n\n\(entry.removal?.text ?? "")\n\nNucleus garde une copie du fichier, puis relance votre shell. Si le reste du PATH a changé, le fichier est remis comme avant. Les fenêtres de terminal déjà ouvertes ne changent pas.")
        }
    }

    private var path: some View {
        List {
            ListExplanation(text: "Dossiers où votre terminal cherche les commandes, dans l'ordre. Nucleus lance votre shell avec sa configuration pour les lire, sans rien modifier. Un dossier introuvable ou en double est ignoré par le terminal : vous pouvez le laisser, ou le retirer quand une simple ligne de vos fichiers l'ajoute.")
            ForEach((report?.path ?? []).filter { matches($0.path) }) { entry in
                HStack(spacing: 10) {
                    Text(verbatim: "\(entry.id + 1)").font(.caption).monospacedDigit().foregroundStyle(.tertiary).frame(width: 24, alignment: .trailing)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(entry.path).font(.callout.monospaced()).textSelection(.enabled)
                        Text(entry.originLabel ?? String(localized: "Origine non trouvée")).font(.technical).foregroundStyle(.secondary)
                    }
                    .lineLimit(1)
                    .truncationMode(.middle)
                    Spacer(minLength: 8)
                    if entry.removal != nil {
                        Button("Retirer...") { pendingRemoval = entry }.controlSize(.small).disabled(state.isBusy || isLoading)
                    }
                    if entry.status != .valid { Badge(text: entry.status.label, color: entry.status.color).help(entry.status.explanation) }
                }
                .padding(.vertical, 2)
            }
        }
        .listStyle(.inset)
    }

    private var variables: some View {
        List {
            ListExplanation(text: "Les valeurs qui ressemblent à un mot de passe ou à un jeton restent masquées.")
            ForEach((report?.variables ?? []).filter { matches($0.name) }) { variable in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(variable.name).font(.callout.monospaced().weight(.medium))
                        Text(variable.displayedValue).font(.technical).foregroundStyle(.secondary).help(variable.displayedValue)
                    }
                    .textSelection(.enabled)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    Spacer(minLength: 8)
                    if let origin = variable.origin { Text(origin.label).font(.technical).foregroundStyle(.tertiary) }
                }
                .padding(.vertical, 2)
            }
        }
        .listStyle(.inset)
    }

    private func matches(_ text: String) -> Bool { search.isEmpty || text.localizedCaseInsensitiveContains(search) }

    private func remove(_ entry: PathEntry) async {
        await state.performOrSimulate(
            .environment, entry.path, title: "Modification du PATH...", simulation: "La ligne serait supprimée après sauvegarde du fichier."
        ) {
            try await PathRepairService(configuration: state.configuration).remove(entry, dryRun: false)
        }
        await load()
    }

    private func load() async {
        isLoading = true
        defer { isLoading = false }
        do {
            report = try await EnvironmentInspector().report()
        } catch is CancellationError {
            return
        } catch {
            state.report(error, title: "Environnement indisponible")
        }
    }
}

private extension PathEntry.Status {
    var color: Color {
        switch self {
        case .valid: .safe
        case .optional: .secondary
        case .duplicate: .caution
        case .missing, .notDirectory, .relative: .critical
        }
    }

    var explanation: String {
        guard case let .duplicate(first) = self else { return "" }
        return String(localized: "Déjà présent plus haut : \(first)")
    }
}
