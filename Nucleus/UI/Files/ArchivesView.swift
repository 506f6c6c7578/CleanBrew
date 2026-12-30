import NucleusCore
import QuickLook
import SwiftUI
import UniformTypeIdentifiers

struct ArchivesView: View {
    @Environment(AppState.self) private var state
    @Environment(ArchivesModel.self) private var model
    @State private var isOpening = false
    @State private var isChoosingSources = false
    @State private var isTargeted = false

    var body: some View {
        @Bindable var model = model

        VStack(spacing: 0) {
            SectionHeader(explanation: "Parcourez une archive avant de l'extraire, ou créez-en une. Rien n'est remplacé : chaque extraction crée un nouvel élément.") {
                Button("Compresser...", systemImage: "plus.rectangle.on.folder") { isChoosingSources = true }
                    .disabled(model.isWorking)
                    .fileImporter(isPresented: $isChoosingSources, allowedContentTypes: [.item, .folder], allowsMultipleSelection: true) { result in
                        if case let .success(urls) = result { model.prepareArchive(of: urls) }
                    }
                Button("Ouvrir une archive...", systemImage: "doc.zipper") { isOpening = true }
                    .disabled(model.isWorking)
                    .fileImporter(isPresented: $isOpening, allowedContentTypes: [.item], allowsMultipleSelection: true) { result in
                        if case let .success(urls) = result { Task { await model.open(urls, state) } }
                    }
            }
            content
                .overlay { if isTargeted { RoundedRectangle(cornerRadius: 10).strokeBorder(.brand, lineWidth: 2).padding(6) } }
                .dropDestination(for: URL.self) { urls, _ in
                    guard !model.isWorking, !urls.isEmpty else { return false }
                    model.receive(urls, state)
                    return true
                } isTargeted: { isTargeted = $0 }
        }
        .loading(model.activity)
        .quickLookPreview($model.previewedFile)
        .sheet(item: $model.draft) { ArchiveCreationView(draft: $0) }
        .sheet(item: $model.passwordRequest) { ArchivePasswordView(request: $0) }
    }

    @ViewBuilder
    private var content: some View {
        if let archive = model.current {
            ArchiveBrowser(archive: archive).id(archive.id)
        } else {
            VStack(spacing: 0) {
                EmptyStateView(
                    title: "Glissez une archive ou des fichiers ici",
                    symbol: AppSection.archives.symbol,
                    message: "Une archive s'ouvre pour être parcourue : ZIP, 7z, RAR, tar, gzip, bzip2, xz, zstd, ISO, CAB et d'autres. Les autres fichiers et les dossiers sont compressés."
                )
                ArchiveResultBar()
            }
        }
    }
}

struct ArchiveResultBar: View {
    @Environment(ArchivesModel.self) private var model

    var body: some View {
        if let result = model.result {
            VStack(alignment: .leading, spacing: 8) {
                Divider()
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        Image(systemName: result.problems.isEmpty ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                            .foregroundStyle(result.problems.isEmpty ? .safe : .caution)
                            .accessibilityHidden(true)
                        Text(result.message).lineLimit(1).truncationMode(.middle)
                        Spacer(minLength: 8)
                        if let url = result.url { FinderButton(url: url).controlSize(.small) }
                        Button("Masquer", systemImage: "xmark", action: model.dismissResult)
                            .labelStyle(.iconOnly)
                            .buttonStyle(.borderless)
                            .help("Masquer")
                    }
                    ProblemList(problems: result.problems)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
            }
        }
    }
}

struct ArchiveBrowser: View {
    @Environment(AppState.self) private var state
    @Environment(ArchivesModel.self) private var model
    @State private var search = ""
    @State private var sortOrder = [KeyPathComparator(\ArchiveNode.name, comparator: .localizedStandard)]
    @State private var isChoosingDestination = false
    let archive: OpenedArchive

    var body: some View {
        VStack(spacing: 0) {
            summary
            ForEach(archive.listing.concerns) { ArchiveConcernRow(concern: $0) }
            Divider()
            path
            Divider()
            table
            ArchiveResultBar()
            actionBar
        }
        .searchable(text: $search, prompt: "Nom dans l'archive")
        .fileImporter(isPresented: $isChoosingDestination, allowedContentTypes: [.folder]) { result in
            if case let .success(url) = result { model.destination = url }
        }
    }

    private var summary: some View {
        @Bindable var model = model

        return HStack(spacing: RowIconView.spacing) {
            AppIcon(url: archive.id, length: RowIconView.length)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    if model.archives.count > 1 {
                        Picker("Archive ouverte", selection: $model.currentID) {
                            ForEach(model.archives) { Text(verbatim: $0.name).tag(OpenedArchive.ID?.some($0.id)) }
                        }
                        .labelsHidden()
                        .fixedSize()
                    } else {
                        Text(archive.name).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                    }
                    if archive.listing.isEncrypted { Badge(text: "Chiffrée", color: .brandSoft) }
                    if archive.listing.archive.volumes.count > 1 {
                        Badge(text: "\(archive.listing.archive.volumes.count) parties", color: .secondary)
                    }
                }
                Text("\(archive.listing.fileCount) fichiers, \(archive.listing.size.formatted(.byteCount(style: .file))) une fois extraits, \(archive.listing.archiveSize.formatted(.byteCount(style: .file))) dans l'archive")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            Button("Vérifier") { Task { await model.test(archive, state) } }
                .help("Relit toute l'archive pour repérer un fichier abîmé, sans rien extraire")
            Button("Fermer l'archive") { model.close(archive) }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private var path: some View {
        HStack(spacing: 4) {
            Button("Dossier parent", systemImage: "arrow.up") { show((archive.folder as NSString).deletingLastPathComponent) }
                .labelStyle(.iconOnly)
                .help("Dossier parent")
                .disabled(archive.folder.isEmpty || !search.isEmpty)
                .padding(.trailing, 4)
            ForEach(Array(crumbs.enumerated()), id: \.element.id) { index, crumb in
                if index > 0 { RowChevron() }
                Button(crumb.name) { show(crumb.id) }
                    .buttonStyle(.plain)
                    .foregroundStyle(crumb.id == archive.folder ? .primary : .secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .layoutPriority(Double(index))
            }
            Spacer(minLength: 0)
        }
        .controlSize(.small)
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
    }

    private var crumbs: [(id: String, name: String)] {
        let names = archive.folder.split(separator: "/").map(String.init)
        return [(id: "", name: archive.name)]
            + names.indices.map { (id: names[...$0].joined(separator: "/"), name: names[$0]) }
    }

    @ViewBuilder
    private var table: some View {
        let rows = rows
        if rows.isEmpty, !search.isEmpty {
            EmptySearchView(search: $search)
        } else if rows.isEmpty {
            EmptyStateView(title: "Dossier vide", symbol: "folder")
        } else {
            Table(rows, selection: selection, sortOrder: $sortOrder) {
                TableColumn("Nom", value: \.name, comparator: .localizedStandard) { ArchiveNodeLabel(node: $0) }
                    .width(min: 200, ideal: 380)
                TableColumn("Taille", value: \.size) { node in SizeText(size: node.kind == .link ? nil : node.size) }
                    .width(min: 70, ideal: 90)
                TableColumn("Dans l'archive", value: \.packedSize) { node in SizeText(size: node.packedSize > 0 ? node.packedSize : nil) }
                    .width(min: 80, ideal: 100)
                TableColumn("Modifié le", value: \.sortDate) { node in
                    Text(node.modification?.formatted(date: .numeric, time: .shortened) ?? "—").foregroundStyle(.secondary).monospacedDigit()
                }
                .width(min: 110, ideal: 140)
            }
            .alternatingRowBackgrounds(.disabled)
            .contextMenu(forSelectionType: ArchiveNode.ID.self) { ids in
                if ids.count == 1, let node = ids.first.flatMap(archive.listing.node) {
                    Button(node.kind == .folder ? "Ouvrir" : "Aperçu") { open(node) }.disabled(node.kind == .link)
                }
                if !ids.isEmpty { Button("Extraire") { extract(ids) } }
            } primaryAction: { ids in
                if ids.count == 1, let node = ids.first.flatMap(archive.listing.node) { open(node) }
            }
            .onKeyPress(.space) {
                guard archive.selection.count == 1, let node = archive.selection.first.flatMap(archive.listing.node), node.kind == .file else { return .ignored }
                open(node)
                return .handled
            }
        }
    }

    private var actionBar: some View {
        VStack(spacing: 0) {
            Divider()
            HStack(spacing: 10) {
                Text("Extraire dans").foregroundStyle(.secondary)
                Menu(model.folder(for: archive).lastPathComponent) {
                    Button("À côté de l'archive") { model.destination = nil }
                    Button("Choisir un dossier...") { isChoosingDestination = true }
                }
                .fixedSize()
                .help(model.folder(for: archive).abbreviatedPath)
                .accessibilityLabel("Extraire dans", of: model.folder(for: archive).lastPathComponent)
                Spacer(minLength: 8)
                if !archive.selection.isEmpty { Button("Extraire la sélection (\(archive.selection.count))") { extract(archive.selection) } }
                Button(state.settings.isDryRun ? "Simuler" : "Tout extraire") { extract(nil) }
                    .prominent()
                    .disabled(archive.listing.entries.isEmpty)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .background(.bar)
    }

    private var rows: [ArchiveNode] {
        let nodes = search.isEmpty ? archive.listing.contents(of: archive.folder) : archive.listing.search(search)
        let sorted = nodes.sorted(using: sortOrder)
        return sorted.filter { $0.kind == .folder } + sorted.filter { $0.kind != .folder }
    }

    private var selection: Binding<Set<ArchiveNode.ID>> {
        Binding { archive.selection } set: { selection in update { $0.selection = selection } }
    }

    private func show(_ folder: String) {
        search = ""
        update {
            $0.folder = folder
            $0.selection = []
        }
    }

    private func open(_ node: ArchiveNode) {
        switch node.kind {
        case .folder: show(node.id)
        case .file: Task { await model.preview(node, of: archive, state) }
        case .link: break
        }
    }

    private func extract(_ selection: Set<ArchiveNode.ID>?) {
        Task { await model.extract(archive, selection: selection, state) }
    }

    private func update(_ transform: (inout OpenedArchive) -> Void) {
        var archive = archive
        transform(&archive)
        model.current = archive
    }
}

private struct ArchiveConcernRow: View {
    private static let maximumItems = 12
    let concern: ArchiveConcern

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: concern.kind.isCritical ? "exclamationmark.octagon.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(concern.kind.isCritical ? .critical : .caution)
                .accessibilityHidden(true)
            Text(concern.kind.title).fontWeight(.medium).lineLimit(1).layoutPriority(1)
            Text(concern.kind.explanation).foregroundStyle(.secondary).lineLimit(1)
            Spacer(minLength: 0)
            if !concern.items.isEmpty { Text(concern.items.count, format: .number).monospacedDigit().foregroundStyle(.secondary) }
        }
        .font(.callout)
        .padding(.horizontal, 16)
        .padding(.bottom, 6)
        .help(help)
        .accessibilityElement(children: .combine)
    }

    private var help: String {
        let names = concern.items.prefix(Self.maximumItems) + (concern.items.count > Self.maximumItems ? ["..."] : [])
        return ([String(localized: concern.kind.explanation)] + names).joined(separator: "\n")
    }
}

private struct ArchiveNodeLabel: View {
    let node: ArchiveNode

    var body: some View {
        HStack(spacing: 8) {
            Image(nsImage: NSWorkspace.shared.icon(for: node.type)).resizable().frame(width: 18, height: 18).accessibilityHidden(true)
            Text(node.name).lineLimit(1).truncationMode(.middle)
            if node.kind == .link { Image(systemName: "arrowshape.turn.up.right").foregroundStyle(.secondary).accessibilityLabel("Lien symbolique") }
            if node.isEncrypted { Image(systemName: "lock").foregroundStyle(.secondary).accessibilityLabel("Chiffré") }
        }
        .help(node.linkTarget.map { "\(node.id) → \($0)" } ?? node.id)
    }
}

private extension ArchiveNode {
    var type: UTType {
        let named = UTType(filenameExtension: (name as NSString).pathExtension, conformingTo: kind == .folder ? .directory : .data)
        guard kind == .folder else { return named ?? .data }
        return named.flatMap { $0.conforms(to: .package) ? $0 : nil } ?? .folder
    }

    var sortDate: Date { modification ?? .distantPast }
}
