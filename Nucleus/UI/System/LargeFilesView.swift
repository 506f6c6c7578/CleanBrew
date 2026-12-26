import NucleusCore
import SwiftUI

struct LargeFilesView: View {
    private static let sizes: [Int64] = [LargeFileInventory.minimumSize, 500_000_000, 1_000_000_000, 5_000_000_000]

    @Environment(AppState.self) private var state
    @Environment(LargeFilesModel.self) private var model

    var body: some View {
        @Bindable var model = model

        VStack(spacing: 0) {
            if !model.unreadableFolders.isEmpty { UnreadableFoldersNotice(folders: model.unreadableFolders) }
            HStack(spacing: 16) {
                Picker("Type", selection: $model.kind) {
                    Text("Tous").tag(LargeFile.Kind?.none)
                    Divider()
                    ForEach(LargeFile.Kind.allCases, id: \.self) { Text($0.title).tag(Optional($0)) }
                }
                Picker("Taille", selection: $model.minimumSize) {
                    ForEach(Self.sizes, id: \.self) { Text("Plus de \($0.formatted(.byteCount(style: .file)))").tag($0) }
                }
                Spacer(minLength: 0)
            }
            .fixedSize(horizontal: false, vertical: true)
            .pickerStyle(.menu)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            Divider()
            CleanupList(
                model: model.cleanup,
                explanation: "Gros fichiers de vos dossiers Bureau, Téléchargements et Vidéos. Nucleus ne sait pas s'ils vous servent encore : vérifiez avant de supprimer.",
                emptyTitle: "Aucun gros fichier",
                emptyMessage: emptyMessage,
                confirmation: "Les fichiers sélectionnés iront dans la Corbeille. S'ils sont dans iCloud Drive, ils disparaîtront aussi de vos autres appareils.",
                scan: { await model.scan(state) },
                clean: { await model.clean(state) }
            ) {
                ForEach(model.cleanup.items) { item in
                    CleanupRow(item: item, model: model.cleanup) {
                        Text((item.file.url.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath)
                            .font(.technical)
                            .truncationMode(.middle)
                        Text(detail(of: item))
                    }
                }
            }
        }
    }

    private var emptyMessage: LocalizedStringResource {
        guard model.kind == nil else { return "Rien ne correspond à ces filtres." }
        let size = model.minimumSize.formatted(.byteCount(style: .file))
        return "Aucun fichier de plus de \(size) sur le Bureau, dans Téléchargements ou dans Vidéos."
    }

    private func detail(of item: LargeFile) -> String {
        let date = item.dateAdded.map { String(localized: "ajouté le \($0.formatted(date: .abbreviated, time: .omitted))") }
        return [String(localized: item.kind.title), date].compactMap { $0 }.joined(separator: " · ")
    }
}

struct UnreadableFoldersNotice: View {
    @Environment(AppState.self) private var state
    let folders: [String]

    var body: some View {
        SectionHeader(explanation: "Dossiers non analysés, faute d'autorisation : \(folders.joined(separator: ", ")).") {
            Button("Autoriser...") { state.isShowingAccessGuide = true }
        }
    }
}
