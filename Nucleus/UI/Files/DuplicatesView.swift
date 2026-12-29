import NucleusCore
import Observation
import SwiftUI

@MainActor
@Observable
final class DuplicatesModel {
    let cleanup = CleanupModel<DuplicateFile>(page: .section(.duplicates))
    private(set) var folder: URL?
    private(set) var unreadableFolders: [String] = []

    var groups: [[DuplicateFile]] {
        Dictionary(grouping: cleanup.visibleItems, by: \.group).values
            .filter { $0.count > 1 }
            .sorted { (reclaimable($0), $1[0].group) > (reclaimable($1), $0[0].group) }
    }

    func choose(_ folder: URL?, _ state: AppState) async {
        do {
            self.folder = try folder.map(DuplicateFinder(safety: state.safety).validate)
            await scan(state)
        } catch {
            state.report(error)
        }
    }

    func scan(_ state: AppState) async {
        let finder = DuplicateFinder(safety: state.safety)
        let folders = folder.map { [$0] } ?? finder.defaultFolders
        await cleanup.scan(state) { await finder.scan(folders, progress: $0) }
        unreadableFolders = finder.unreadableFolders(among: folders)
    }

    func keep(_ file: DuplicateFile) {
        cleanup.update { item in
            guard item.group == file.group else { return item }
            var item = item
            item.isOriginal = item.id == file.id
            return item
        }
    }

    func clean(_ state: AppState) async {
        let files = Set(cleanup.selectedFiles)
        let selected = cleanup.items.filter { files.contains($0.file) }
        let refused = await Self.refused(selected, among: cleanup.items)
        let refusedURLs = Set(refused.map(\.url))
        guard let outcomes = await state.clean(files.filter { !refusedURLs.contains($0.url) }, sizes: cleanup.selectedSizes, origin: String(localized: "Doublons"), refused: refused) else { return }
        cleanup.apply(outcomes)
    }

    private func reclaimable(_ group: [DuplicateFile]) -> Int64 { group[0].size * Int64(group.count - 1) }

    private nonisolated static func refused(_ selection: [DuplicateFile], among files: [DuplicateFile]) async -> [CleaningOutcome] {
        DuplicateFinder.refused(selection, among: files)
    }
}

struct DuplicatesView: View {
    @Environment(AppState.self) private var state
    @Environment(DuplicatesModel.self) private var model
    @State private var isChoosingFolder = false

    var body: some View {
        VStack(spacing: 0) {
            SectionHeader(explanation: "Fichiers de plus de \(DuplicateFinder.minimumSize.formatted(.byteCount(style: .file))) au contenu identique. Nucleus verrouille le plus ancien de chaque groupe. Les dépôts Git et les photothèques sont ignorés.") {
                Menu(folderName) {
                    Button("Tous vos dossiers personnels") { Task { await model.choose(nil, state) } }
                    Button("Choisir un dossier...") { isChoosingFolder = true }
                }
                .fixedSize()
                .disabled(isBusy)
                .accessibilityLabel("Dossier analysé", of: folderName)
                Button("Relancer l'analyse", systemImage: "arrow.clockwise") { Task { await model.scan(state) } }.disabled(isBusy)
            }
            if !model.unreadableFolders.isEmpty { UnreadableFoldersNotice(folders: model.unreadableFolders) }
            CleanupList(
                model: model.cleanup,
                emptyTitle: "Aucun doublon",
                emptyMessage: "Chaque fichier analysé est unique.",
                confirmation: "Les copies sélectionnées iront dans la Corbeille. L'exemplaire conservé est vérifié juste avant. Si les fichiers sont dans iCloud Drive, les copies disparaîtront aussi de vos autres appareils.",
                scan: { await model.scan(state) },
                clean: { await model.clean(state) }
            ) {
                ForEach(model.groups, id: \.[0].group, content: section)
            }
        }
        .fileImporter(isPresented: $isChoosingFolder, allowedContentTypes: [.folder]) { result in
            if case let .success(url) = result { Task { await model.choose(url, state) } }
        }
    }

    private var isBusy: Bool { model.cleanup.isScanning || state.isCleaning }

    private var folderName: String { model.folder?.lastPathComponent ?? String(localized: "Tous vos dossiers personnels") }

    private func section(for files: [DuplicateFile]) -> some View {
        Section {
            ForEach(files) { file in
                HStack(spacing: 10) {
                    CleanupRow(item: file, model: model.cleanup, icon: .file(file.file.url)) {
                        HStack(spacing: 6) {
                            if file.isOriginal { Badge(text: "Conservé", color: .safe) }
                            Text(file.file.url.deletingLastPathComponent().abbreviatedPath)
                                .font(.technical)
                                .truncationMode(.middle)
                        }
                    }
                    if !file.isOriginal { Button("Garder celui-ci") { model.keep(file) }.controlSize(.small) }
                }
            }
        } header: {
            Text("\(files.count) exemplaires, \(files[0].size.formatted(.byteCount(style: .file))) chacun")
        }
    }
}
