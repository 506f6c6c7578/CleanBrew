import NucleusCore
import SwiftUI

struct ArchivePasswordView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var password = ""
    let request: PasswordRequest

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("\(request.name) est protégée").font(.headline).lineLimit(1).truncationMode(.middle)
                Text("Le mot de passe reste en mémoire jusqu'à la fermeture de l'archive. Il n'est ni enregistré ni écrit dans le journal.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            SecureField("Mot de passe", text: $password).textFieldStyle(.roundedBorder)
            if request.isRetry {
                Label("Le mot de passe est incorrect", systemImage: "exclamationmark.triangle.fill").font(.callout).foregroundStyle(.critical)
            }
            HStack {
                Spacer()
                Button("Annuler") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Déverrouiller") {
                    request.answer(password)
                    dismiss()
                }
                .prominent()
                .keyboardShortcut(.defaultAction)
                .disabled(password.isEmpty)
            }
        }
        .padding(20)
        .frame(width: 420)
        .onDisappear { request.answer(nil) }
    }
}

struct ArchiveCreationView: View {
    private static let maximumSourcesHeight: CGFloat = 130

    @Environment(AppState.self) private var state
    @Environment(ArchivesModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var sources: [URL]
    @State private var recipe: ArchiveRecipe
    @State private var folder: URL
    @State private var isProtected = false
    @State private var password = ""
    @State private var confirmation = ""
    @State private var isAdding = false
    @State private var isChoosingFolder = false

    init(draft: ArchivesModel.Draft) {
        _sources = State(initialValue: draft.sources)
        _recipe = State(initialValue: ArchiveRecipe(name: ArchiveRecipe.suggestedName(for: draft.sources)))
        _folder = State(initialValue: draft.sources.first?.deletingLastPathComponent() ?? .homeDirectory)
    }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                sourcesSection
                formatSection
                if recipe.format.supportsPassword { protectionSection }
                optionsSection
            }
            .formStyle(.grouped)
            Divider()
            HStack(spacing: 10) {
                if let problem { Label { Text(problem) } icon: { Image(systemName: "exclamationmark.triangle.fill") }.font(.callout).foregroundStyle(.caution) }
                Spacer(minLength: 8)
                Button("Annuler") { dismiss() }.keyboardShortcut(.cancelAction)
                Button(state.settings.isDryRun ? "Simuler" : "Créer l'archive", action: create)
                    .prominent()
                    .keyboardShortcut(.defaultAction)
                    .disabled(problem != nil || !isComplete || model.isWorking)
            }
            .padding(16)
        }
        .frame(width: 560, height: 570)
    }

    private var sourcesSection: some View {
        Section {
            ScrollView {
                VStack(spacing: 6) {
                    ForEach(sources, id: \.self) { source in
                        HStack(spacing: 8) {
                            AppIcon(url: source)
                            Text(source.lastPathComponent).lineLimit(1).truncationMode(.middle).help(source.abbreviatedPath)
                            Spacer(minLength: 8)
                            Button("Retirer", systemImage: "minus.circle") { sources.removeAll { $0 == source } }
                                .labelStyle(.iconOnly)
                                .buttonStyle(.borderless)
                                .accessibilityLabel("Retirer", of: source.lastPathComponent)
                        }
                    }
                }
            }
            .frame(maxHeight: Self.maximumSourcesHeight)
            .fixedSize(horizontal: false, vertical: true)
            .scrollBounceBehavior(.basedOnSize)
        } header: {
            HStack {
                Text("\(sources.count) éléments à compresser")
                Spacer()
                Button("Ajouter...") { isAdding = true }
                    .controlSize(.small)
                    .fileImporter(isPresented: $isAdding, allowedContentTypes: [.item, .folder], allowsMultipleSelection: true) { result in
                        if case let .success(urls) = result { sources += urls.filter { !sources.contains($0) } }
                    }
            }
        }
    }

    private var formatSection: some View {
        Section {
            TextField("Nom", text: $recipe.name)
            Picker("Format", selection: $recipe.format) {
                ForEach(ArchiveFormat.allCases) { Text(verbatim: "." + $0.rawValue).tag($0) }
            }
            if recipe.format.supportsLevels {
                Picker("Compression", selection: $recipe.level) {
                    ForEach(levels) { Text($0.title).tag($0) }
                }
            }
            LabeledContent("Dossier") {
                Button(folder.lastPathComponent) { isChoosingFolder = true }
                    .help(folder.abbreviatedPath)
                    .accessibilityLabel("Dossier", of: folder.lastPathComponent)
                    .fileImporter(isPresented: $isChoosingFolder, allowedContentTypes: [.folder]) { result in
                        if case let .success(url) = result { folder = url }
                    }
            }
        } footer: {
            Text(recipe.format.explanation).font(.callout).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
        }
        .onChange(of: recipe.format) { if !levels.contains(recipe.level) { recipe.level = .normal } }
    }

    private var protectionSection: some View {
        Section {
            Toggle("Protéger par un mot de passe", isOn: $isProtected)
            if isProtected {
                SecureField("Mot de passe", text: $password)
                SecureField("Confirmer le mot de passe", text: $confirmation)
                if recipe.format.supportsHiddenNames { Toggle("Cacher aussi le nom des fichiers", isOn: $recipe.hidesNames) }
            }
        } footer: {
            if isProtected {
                Text(recipe.format == .zip
                    ? "Chiffrement AES-256. Le nom et la taille des fichiers restent visibles. Un mot de passe oublié ne peut pas être retrouvé."
                    : "Chiffrement AES-256. Un mot de passe oublié ne peut pas être retrouvé.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private var optionsSection: some View {
        Section {
            if recipe.format.supportsVolumes {
                Picker("Découper en parties", selection: $recipe.volumeSize) {
                    Text("Non").tag(Int64?.none)
                    ForEach(ArchiveRecipe.volumeSizes, id: \.self) { Text($0.formatted(.byteCount(style: .file))).tag(Int64?.some($0)) }
                }
            }
            Toggle("Ignorer les fichiers propres à macOS", isOn: $recipe.skipsSystemFiles)
                .help("Laisse de côté les fichiers .DS_Store et ._, inutiles sur un autre ordinateur")
        }
    }

    private var levels: [ArchiveRecipe.Level] {
        ArchiveRecipe.Level.allCases.filter { $0 != .store || recipe.format.supportsPassword }
    }

    private var usesPassword: Bool { isProtected && recipe.format.supportsPassword }

    private var isComplete: Bool { !sources.isEmpty && !recipe.name.isEmpty && (!usesPassword || !password.isEmpty && password == confirmation) }

    private var problem: LocalizedStringResource? {
        guard usesPassword, !password.isEmpty else { return nil }
        do throws(ArchiveError) {
            try ArchiveService.validate(password, for: recipe.format)
        } catch {
            return error.message
        }
        return confirmation.isEmpty || password == confirmation ? nil : "Les deux mots de passe sont différents"
    }

    private func create() {
        var recipe = recipe
        recipe.password = usesPassword ? password : nil
        if !recipe.format.supportsVolumes { recipe.volumeSize = nil }
        let (sources, folder) = (sources, folder)
        dismiss()
        Task { await model.create(recipe, from: sources, in: folder, state) }
    }
}
