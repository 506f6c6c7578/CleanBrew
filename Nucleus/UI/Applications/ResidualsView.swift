import NucleusCore
import SwiftUI

struct ResidualsView: View {
    @Environment(AppState.self) private var state
    @Environment(SettingsStore.self) private var settings
    let model: ResidualsModel
    let onClose: () -> Void

    var body: some View {
        if let completion = model.completion {
            UninstallCompletionView(completion: completion, onClose: onClose)
        } else {
            VStack(spacing: 0) {
                header
                Divider()
                content.loading(isScanning ? Activity(title: "Recherche des fichiers...", progress: model.cleanup.progress ?? WorkProgress()) : nil)
                actionBar
            }
            .task { await model.scan() }
            .onDisappear(perform: model.cleanup.cancel)
        }
    }

    private var isScanning: Bool { model.cleanup.isScanning || !model.cleanup.hasScanned }

    private var header: some View {
        HStack(alignment: .top, spacing: 12) {
            AppIcon(url: model.app.identity.bundleURL, length: 48)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(model.app.identity.displayName).font(.title3.weight(.semibold)).foregroundStyle(.primary)
                    Badge(verbatim: model.app.source.label, color: model.app.source.color)
                }
                Text(model.app.identity.bundleIdentifier).textSelection(.enabled)
                Text(applicationSummary)
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .lineLimit(1)
            Spacer(minLength: 0)
            HStack(spacing: 10) {
                Button("Relancer l'analyse", systemImage: "arrow.clockwise") { Task { await model.scan() } }
                    .disabled(model.cleanup.isScanning || state.isCleaning)
                    .help("Relancer l'analyse")
                Button("Fermer", systemImage: "xmark", action: onClose)
                    .keyboardShortcut(.cancelAction)
                    .help("Fermer le panneau (Échap)")
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
        }
        .padding(16)
    }

    private var applicationSummary: String {
        let version = model.app.version.map { String(localized: "Version \($0)") }
        let size = state.applications.first { $0.id == model.app.id }?.size?.formatted(.byteCount(style: .file))
        return [version, size].compactMap { $0 }.joined(separator: " · ")
    }

    @ViewBuilder
    private var content: some View {
        if model.cleanup.items.isEmpty, !isScanning {
            EmptyStateView(
                title: "Aucun fichier résiduel",
                symbol: "checkmark.circle",
                message: isResidualOnly ? nil : "Seule l'application sera supprimée."
            )
        } else {
            List {
                ScoredSections(model: model.cleanup) { ArtifactDetail(item: $0) }
            }
            .listStyle(.inset)
        }
    }

    private var actionBar: some View {
        CleanupBar(
            model: model.cleanup,
            title: isResidualOnly ? "Nettoyer" : "Désinstaller",
            confirmation: confirmation,
            allowsEmptySelection: !isResidualOnly
        ) { await model.uninstall() }
    }

    private var isResidualOnly: Bool { model.isApplicationRemoved && model.cask == nil }

    private var uncertainCount: Int {
        let selection = model.cleanup.selection
        return model.cleanup.items.count { $0.confidence == .weak && selection.contains($0.id) }
    }

    private var confirmation: String {
        ((isResidualOnly ? [] : applicationWarnings) + fileWarnings).map { String(localized: $0) }.joined(separator: " ")
    }

    private var fileWarnings: [LocalizedStringResource] {
        let warning: LocalizedStringResource = "Les fichiers sélectionnés iront dans la Corbeille. Ils peuvent contenir vos données : documents, sessions ou machines virtuelles."
        return uncertainCount == 0 ? [warning] : [warning, "Attention : \(uncertainCount) éléments à vérifier dans votre sélection."]
    }

    private var applicationWarnings: [LocalizedStringResource] {
        let quit: LocalizedStringResource = "\(model.app.identity.displayName) sera quittée si elle est ouverte."
        guard let cask = model.cask else { return [quit, "L'application ira dans la Corbeille."] }
        let removal: LocalizedStringResource = "Homebrew supprimera l'application sans passer par la Corbeille (cask \(cask.token))."
        guard settings.usesHomebrewZap else { return [quit, removal] }
        return [quit, removal, "L'option --zap est active : Homebrew supprimera aussi des fichiers que vous avez décochés."]
    }
}

private struct ArtifactDetail: View {
    let item: ArtifactItem

    var body: some View {
        if item.isLocked {
            Label("Conservé, partagé avec \(item.sharedWith.joined(separator: ", "))", systemImage: "lock.fill")
                .foregroundStyle(.caution)
        } else {
            Text("\(item.locationName) · \(item.evidence.explanation)")
                .help("\(item.url.path)\n\(item.evidence.explanation)")
        }
    }
}
