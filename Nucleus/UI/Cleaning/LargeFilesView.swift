import NucleusCore
import SwiftUI

struct LargeFilesView: View {
    @Environment(AppState.self) private var state
    @Environment(LargeFilesModel.self) private var model

    var body: some View {
        VStack(spacing: 0) {
            if !model.unreadableFolders.isEmpty { UnreadableFoldersNotice(folders: model.unreadableFolders) }
            CleanupList(
                model: model.cleanup,
                explanation: "Gros fichiers de vos dossiers Bureau, Téléchargements et Vidéos. Nucleus ne sait pas s'ils vous servent encore : vérifiez avant de supprimer.",
                emptyTitle: "Aucun gros fichier",
                emptyMessage: "Aucun fichier de plus de \(LargeFileInventory.minimumSize.formatted(.byteCount(style: .file))) sur le Bureau, dans Téléchargements ou dans Vidéos.",
                confirmation: "Les fichiers sélectionnés iront dans la Corbeille. S'ils sont dans iCloud Drive, ils disparaîtront aussi de vos autres appareils.",
                scan: { await model.scan(state) },
                clean: { await model.clean(state) }
            ) {
                ForEach(model.cleanup.visibleItems) { item in
                    CleanupRow(item: item, model: model.cleanup, icon: .file(item.file.url)) {
                        Text(item.file.url.deletingLastPathComponent().abbreviatedPath)
                            .font(.technical)
                            .truncationMode(.middle)
                        Text(detail(of: item))
                    }
                }
            }
        }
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
