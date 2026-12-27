import NucleusCore
import SwiftUI

struct ExtensionsView: View {
    @Environment(AppState.self) private var state
    @Environment(SettingsStore.self) private var settings
    @State private var extensions: [AppExtension] = []
    @State private var plugins: [PluginBundle] = []
    @State private var isLoading = true
    @State private var pendingRemoval: PluginBundle?

    private let service = ExtensionService()

    var body: some View {
        Group {
            if extensions.isEmpty, plugins.isEmpty, !isLoading {
                EmptyStateView(title: "Aucune extension tierce", symbol: "puzzlepiece.extension")
            } else {
                List {
                    if !isLoading {
                        ListExplanation(text: "Modules que vos applications ajoutent au Finder, à Safari ou au système. Ceux d'Apple sont masqués.")
                    }
                    if !extensions.isEmpty { Section("Extensions d'applications") { ForEach(extensions, content: row) } }
                    if !plugins.isEmpty { Section("Plugins installés") { ForEach(plugins, content: pluginRow) } }
                }
                .listStyle(.inset)
            }
        }
        .loading(isLoading ? Activity(title: "Lecture des extensions...") : nil)
        .task { await load() }
        .confirmationDialog(
            "Supprimer \(pendingRemoval?.file.url.lastPathComponent ?? "") ?",
            isPresented: Binding { pendingRemoval != nil } set: { if !$0 { pendingRemoval = nil } },
            presenting: pendingRemoval
        ) { plugin in
            Button(settings.isDryRun ? "Simuler" : "Mettre à la Corbeille", role: .destructive) { Task { await remove(plugin) } }
            Button("Annuler", role: .cancel) {}
        } message: { _ in
            Text("Le plugin ira dans la Corbeille et pourra être restauré depuis l'historique.")
        }
    }

    private func row(for item: AppExtension) -> some View {
        HStack(spacing: 10) {
            AppIcon(url: item.url, length: 28)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(item.name).fontWeight(.medium)
                    Badge(text: item.kind.label, color: .brandSoft)
                }
                Text(item.identifier).font(.technical).foregroundStyle(.secondary)
            }
            .lineLimit(1)
            Spacer(minLength: 8)
            if item.kind.isSwitchable {
                Toggle("Active", isOn: Binding { item.isEnabled } set: { isEnabled in Task { await setEnabled(isEnabled, item) } })
                    .toggleStyle(.switch)
                    .tint(.brand)
                    .labelsHidden()
                    .disabled(settings.isDryRun)
            } else {
                Text(item.kind.isManagedBySafari ? "Se gère dans Safari" : "Se gère dans les Réglages Système")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 3)
        .help(item.ownerName.map { String(localized: "Fournie par \($0)") } ?? item.url.path)
        .contextMenu { finderButton(for: item.url) }
    }

    private func pluginRow(for plugin: PluginBundle) -> some View {
        HStack(spacing: 10) {
            AppIcon(url: plugin.file.url, length: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(plugin.file.url.lastPathComponent).fontWeight(.medium)
                Text(plugin.file.url.path).font(.technical).foregroundStyle(.secondary).truncationMode(.middle)
            }
            .lineLimit(1)
            Spacer(minLength: 8)
            Button("Supprimer", systemImage: "trash") { pendingRemoval = plugin }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .disabled(state.isBusy)
        }
        .padding(.vertical, 3)
        .contextMenu { finderButton(for: plugin.file.url) }
    }

    private func finderButton(for url: URL) -> some View {
        Button("Afficher dans le Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
    }

    private func load() async {
        async let extensions = service.extensions()
        async let plugins = service.plugins(safety: state.safety)
        (self.extensions, self.plugins) = await (extensions, plugins)
        isLoading = false
    }

    private func setEnabled(_ isEnabled: Bool, _ item: AppExtension) async {
        await state.track(.extensions, item.name) { log in
            await log.write(isEnabled ? String(localized: "Activé") : String(localized: "Désactivé"))
            try await service.setEnabled(isEnabled, for: item)
        }
        await load()
    }

    private func remove(_ plugin: PluginBundle) async {
        let outcomes = await state.clean([plugin.file], origin: String(localized: "Plugins")) ?? []
        if let problem = outcomes.compactMap(\.problem).first {
            state.alert = AlertContent(title: "Suppression impossible", reason: problem)
        }
        await load()
    }
}
