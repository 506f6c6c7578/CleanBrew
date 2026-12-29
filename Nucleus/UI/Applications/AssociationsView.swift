import NucleusCore
import SwiftUI

struct AssociationsView: View {
    @Environment(AppState.self) private var state
    @State private var associations: [FileAssociation] = []
    @State private var searched: FileAssociation?
    @State private var search = ""
    @State private var isLoading = true
    @State private var isConfirmingRebuild = false
    @State private var isRebuilding = false

    private let service = FileAssociationService()

    var body: some View {
        VStack(spacing: 0) {
            SectionHeader(explanation: "Choisissez l'app qui ouvre chaque type de fichier. Pour un type absent de la liste, saisissez son extension.") {
                Button("Réparer « Ouvrir avec »...") { isConfirmingRebuild = true }.disabled(isRebuilding || state.settings.isDryRun)
            }
            content
                .loading(isRebuilding ? Activity(title: "Reconstruction de la liste...") : nil)
                .loading(isLoading ? Activity(title: "Lecture des associations...") : nil)
        }
        .searchable(text: $search, prompt: "Extension, par exemple md")
        .task { await load() }
        .task(id: search) {
            let service = service
            let name = search.trimmingCharacters(in: [" ", "."])
            searched = await Self.associations(for: [name], service).first
        }
        .confirmationDialog("Réparer le menu « Ouvrir avec » ?", isPresented: $isConfirmingRebuild) {
            Button("Réparer") { Task { await rebuild() } }
            Button("Annuler", role: .cancel) {}
        } message: {
            Text("macOS relira la liste de vos applications pour retirer les doublons et les apps disparues. Vos choix sont conservés.")
        }
    }

    @ViewBuilder
    private var content: some View {
        if rows.isEmpty, !search.isEmpty {
            EmptySearchView(search: $search)
        } else {
            List(rows, rowContent: row).listStyle(.inset)
        }
    }

    private var rows: [FileAssociation] {
        guard !search.isEmpty else { return associations }
        let matches = associations.filter {
            $0.fileExtension.localizedCaseInsensitiveContains(search) || $0.typeName.localizedCaseInsensitiveContains(search)
                || $0.current?.name.localizedCaseInsensitiveContains(search) == true
        }
        guard let searched, !matches.contains(where: { $0.id == searched.id }) else { return matches }
        return [searched] + matches
    }

    private func row(for association: FileAssociation) -> some View {
        HStack(spacing: 12) {
            Text(".\(association.fileExtension)").font(.body.monospaced()).frame(width: 70, alignment: .leading)
            Text(association.typeName).foregroundStyle(.secondary)
            Spacer(minLength: 8)
            if let current = association.current { AppIcon(url: current.url) }
            Picker(selection: Binding { association.current } set: { change(association, to: $0) }) {
                if association.current == nil { Text("Aucune").tag(FileAssociation.Handler?.none) }
                ForEach(association.candidates) { Text($0.name).tag(Optional($0)) }
            } label: {
                Text(verbatim: ".\(association.fileExtension)")
            }
            .labelsHidden()
            .frame(width: 220)
            .disabled(state.settings.isDryRun)
        }
        .lineLimit(1)
        .padding(.vertical, 3)
    }

    private func change(_ association: FileAssociation, to handler: FileAssociation.Handler?) {
        guard let handler, handler != association.current else { return }
        Task {
            await state.track(.associations, ".\(association.fileExtension)", failure: "Association non modifiée") { log in
                await log.write(handler.name)
                try await service.setHandler(handler, for: association)
            }
            let updated = await Self.associations(for: [association.fileExtension], service).first
            if let index = associations.firstIndex(where: { $0.id == association.id }), let updated { associations[index] = updated }
            if searched?.id == association.id { searched = updated }
        }
    }

    private func load() async {
        associations = await Self.associations(for: FileAssociationService.commonExtensions, service)
        isLoading = false
    }

    private func rebuild() async {
        isRebuilding = true
        defer { isRebuilding = false }
        await state.track(.associations, String(localized: "Reconstruction de la liste...")) { _ in try await service.rebuildApplicationList() }
        await load()
    }

    private static func associations(for extensions: [String], _ service: FileAssociationService) async -> [FileAssociation] {
        await extensions.concurrentCompactMap { service.association(for: $0) }
    }
}
