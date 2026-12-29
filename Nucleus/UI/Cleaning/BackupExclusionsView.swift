import NucleusCore
import SwiftUI

extension ScanModel where Value == [BackupFolder] {
    func scan(_ state: AppState) async {
        let safety = state.safety
        await scan(state) { try await BackupExclusionService().folders(safety: safety, progress: $0) }
    }

    func setExcluded(_ isExcluded: Bool, _ folders: [BackupFolder], _ state: AppState) async {
        let safety = state.safety
        await state.track(.backups, folders.map(\.name).formatted(.list(type: .and)), failure: "Dossier non modifié") { log in
            for folder in folders {
                try await Self.apply(isExcluded, folder, safety)
                await log.write(isExcluded ? String(localized: "Exclu : \(folder.id)") : String(localized: "Sauvegardé à nouveau : \(folder.id)"))
                self.setStatus(isExcluded ? .excluded : .included, of: folder)
            }
        }
    }

    private func setStatus(_ status: BackupFolder.Status, of folder: BackupFolder) {
        update { folders in
            folders.map { item in
                guard item.id == folder.id else { return item }
                var item = item
                item.status = status
                return item
            }
        }
    }

    private nonisolated static func apply(_ isExcluded: Bool, _ folder: BackupFolder, _ safety: SafetyGuard) async throws {
        try await BackupExclusionService().setExcluded(isExcluded, folder, safety: safety)
    }
}

struct BackupExclusionsView: View {
    @Environment(AppState.self) private var state
    @Environment(SettingsStore.self) private var settings
    @Environment(ScanModel<[BackupFolder]>.self) private var model
    @State private var isConfirming = false
    @State private var isApplying = false

    var body: some View {
        content
            .loading(model.isScanning || !model.hasScanned ? Activity(title: "Recherche des dossiers recréables...", progress: model.progress ?? WorkProgress()) : nil)
            .task { if !model.hasScanned { await model.scan(state) } }
            .confirmationDialog("Exclure tous ces dossiers des sauvegardes ?", isPresented: $isConfirming) {
                Button("Tout exclure") { apply(true, included) }
                Button("Annuler", role: .cancel) {}
            } message: {
                Text("Time Machine ne les copiera plus. Les dossiers restent sur votre Mac, et vous pourrez les inclure à nouveau ici.")
            }
    }

    @ViewBuilder
    private var content: some View {
        if let problem = model.problem {
            EmptyStateView(title: "Exclusions illisibles", symbol: "exclamationmark.triangle", message: "\(problem.localizedDescription)")
        } else if folders.isEmpty, model.hasScanned {
            EmptyStateView(title: "Aucun dossier recréable", symbol: "checkmark.circle", message: "Nucleus cherche les dépendances de vos projets et les caches de vos outils.")
        } else {
            List {
                ListExplanation(text: "Vos outils savent recréer ces dossiers : les sauvegarder ralentit Time Machine et remplit son disque. Un outil qui supprime puis recrée un dossier efface aussi son exclusion.")
                Section {
                    ForEach(folders, content: row)
                } header: {
                    HStack {
                        Text("\(includedSize) encore sauvegardés")
                        Spacer()
                        Button("Tout exclure...") { isConfirming = true }
                            .controlSize(.small)
                            .disabled(included.isEmpty || isApplying || settings.isDryRun)
                    }
                }
            }
            .listStyle(.inset)
        }
    }

    private var folders: [BackupFolder] { model.value ?? [] }
    private var included: [BackupFolder] { folders.filter { $0.status == .included } }
    private var includedSize: String { included.reduce(0) { $0 + $1.size }.formatted(.byteCount(style: .file)) }

    private func row(for folder: BackupFolder) -> some View {
        ItemRow(icon: .symbol(folder.content.symbol), title: folder.name) {
            if folder.status != .included { Badge(text: folder.status.label, color: folder.status == .excluded ? .safe : .secondary) }
        } detail: {
            Text(folder.file.url.abbreviatedPath).font(.technical).truncationMode(.middle)
        } trailing: {
            SizeText(size: folder.size).font(.callout)
            Toggle("Exclure des sauvegardes", isOn: Binding { folder.status != .included } set: { apply($0, [folder]) })
                .toggleStyle(.switch)
                .tint(.brand)
                .labelsHidden()
                .disabled(folder.status == .excludedByMacOS || isApplying || settings.isDryRun)
                .accessibilityLabel("Exclure des sauvegardes", of: folder.name)
        }
        .contextMenu { FinderButton(url: folder.file.url) }
    }

    private func apply(_ isExcluded: Bool, _ folders: [BackupFolder]) {
        guard !isApplying else { return }
        isApplying = true
        Task {
            await model.setExcluded(isExcluded, folders, state)
            isApplying = false
        }
    }
}

private extension BackupFolder.Content {
    var symbol: String {
        switch self {
        case .cache: "hammer"
        case let .project(artifact): artifact.symbol
        }
    }
}
