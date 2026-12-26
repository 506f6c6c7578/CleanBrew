import NucleusCore
import SwiftUI
import UniformTypeIdentifiers

struct ProfilesView: View {
    @Environment(AppState.self) private var state
    @State private var brewfile: Brewfile?
    @State private var exported: BrewfileDocument?
    @State private var isExporting = false
    @State private var isImporting = false
    @State private var isPreparing = false
    @State private var isConfirming = false

    var body: some View {
        VStack(spacing: 0) {
            SectionHeader(explanation: "Un Brewfile liste vos paquets Homebrew. Gardez-le pour retrouver le même environnement sur un autre Mac.") {
                Button("Exporter...") { Task { await export() } }
                Button("Importer...") { isImporting = true }.prominent()
            }
            .disabled(state.isBusy || isPreparing)
            content.loading(isPreparing ? Activity(title: "Lecture de votre environnement...") : nil)
        }
        .fileExporter(isPresented: $isExporting, document: exported, contentType: .data, defaultFilename: "Brewfile") { result in
            if case let .failure(error) = result { state.report(error, title: "Export impossible") }
        }
        .fileImporter(isPresented: $isImporting, allowedContentTypes: [.data]) { result in
            Task { await load(result) }
        }
        .confirmationDialog("Installer les paquets manquants ?", isPresented: $isConfirming, presenting: brewfile) { brewfile in
            Button("Installer") { state.install(brewfile) }
            Button("Annuler", role: .cancel) {}
        } message: { _ in
            Text("Homebrew installera ce qui manque, sans mettre à jour ni supprimer le reste. Les dépôts tiers listés seront ajoutés.")
        }
    }

    @ViewBuilder
    private var content: some View {
        if let brewfile {
            VStack(spacing: 0) {
                List {
                    ForEach(Brewfile.Kind.allCases, id: \.self) { kind in
                        let entries = brewfile.entries.filter { $0.kind == kind }
                        if !entries.isEmpty { Section("\(kind.title) (\(entries.count))") { ForEach(entries, content: row) } }
                    }
                }
                .listStyle(.inset)
                Divider()
                HStack {
                    Text("\(brewfile.entries.count.counted("élément")) dans ce profil").foregroundStyle(.secondary)
                    Spacer()
                    Button("Fermer") { self.brewfile = nil }
                    Button("Installer les paquets manquants...") { isConfirming = true }
                        .prominent()
                        .disabled(state.isBusy)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(.bar)
            }
        } else {
            EmptyStateView(
                title: "Sauvegardez ou restaurez vos paquets",
                symbol: "doc.text",
                message: "Avant une installation, Nucleus vérifie le fichier et vous montre son contenu."
            )
        }
    }

    private func row(for entry: Brewfile.Entry) -> some View {
        HStack {
            Text(entry.source).font(.callout.monospaced()).lineLimit(1).truncationMode(.middle).help(entry.source)
            Spacer(minLength: 8)
            if isInstalled(entry) { Badge(text: "Déjà installé", color: .safe) }
        }
    }

    private func isInstalled(_ entry: Brewfile.Entry) -> Bool {
        let packages = switch entry.kind {
        case .brew: state.inventory.formulae
        case .cask: state.inventory.casks
        case .tap, .mas, .vscode: [BrewPackage]()
        }
        return packages.contains { $0.token == entry.name || $0.token.hasSuffix("/" + entry.name) }
    }

    private func export() async {
        isPreparing = true
        defer { isPreparing = false }
        do {
            exported = BrewfileDocument(data: try await state.brew.exportBundle())
            isExporting = true
        } catch {
            state.report(error, title: "Export impossible")
        }
    }

    private func load(_ result: Result<URL, any Error>) async {
        do {
            brewfile = try await Self.read(result.get())
        } catch {
            state.report(error, title: "Brewfile refusé")
        }
    }

    private nonisolated static func read(_ url: URL) async throws -> Brewfile {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        return try Brewfile(handle.read(upToCount: Brewfile.maximumSize + 1) ?? Data())
    }
}

private struct BrewfileDocument: FileDocument {
    static let readableContentTypes = [UTType.data]

    let data: Data

    init(data: Data) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}
