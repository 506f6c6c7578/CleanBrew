import NucleusCore
import SwiftUI

struct HostsView: View {
    private static let maximumRows = 500

    @Environment(AppState.self) private var state
    @Environment(SettingsStore.self) private var settings
    @State private var saved: HostsFile?
    @State private var draft = HostsFile(text: "")
    @State private var search = ""
    @State private var isAdding = false
    @State private var pendingProfile: HostsFile.Profile?

    var body: some View {
        VStack(spacing: 0) {
            SectionHeader(explanation: "Associe des noms à des adresses sur ce Mac, pour le développement ou pour bloquer un site. Regroupez vos lignes dans des profils pour les activer ensemble.") {
                Button("Ajouter...", systemImage: "plus") { isAdding = true }.disabled(saved == nil)
                Button("Actualiser", systemImage: "arrow.clockwise") { Task { await load() } }.disabled(hasChanges)
            }
            content
            if hasChanges { saveBar.appears(from: .bottom) }
        }
        .animates(hasChanges)
        .searchable(text: $search, prompt: "Nom ou adresse")
        .task { if saved == nil { await load() } }
        .sheet(isPresented: $isAdding) {
            HostsAdditionView(profiles: draft.profiles.map(\.name)) { additions, profile in draft.add(additions, profile: profile) }
        }
        .confirmationDialog(
            "Supprimer le profil \(pendingProfile?.name ?? "") ?",
            isPresented: Binding { pendingProfile != nil } set: { if !$0 { pendingProfile = nil } },
            presenting: pendingProfile
        ) { profile in
            Button("Supprimer", role: .destructive) { draft.removeProfile(profile.name) }
            Button("Annuler", role: .cancel) {}
        } message: { _ in
            Text("Ses lignes seront retirées du fichier quand vous enregistrerez.")
        }
    }

    private var hasChanges: Bool { saved.map { $0 != draft } ?? false }

    @ViewBuilder
    private var content: some View {
        let entries = draft.entries.filter(matches)
        if entries.isEmpty, !search.isEmpty {
            EmptySearchView(search: $search)
        } else {
            List {
                ForEach(draft.profiles) { profile in
                    let visible = entries.filter { $0.profile == profile.name }
                    if search.isEmpty || !visible.isEmpty {
                        Section {
                            rows(for: visible)
                        } header: {
                            header(of: profile)
                        }
                    }
                }
                Section("Sans profil") {
                    rows(for: entries.filter { $0.profile == nil })
                }
            }
            .listStyle(.inset)
        }
    }

    @ViewBuilder
    private func rows(for entries: [HostsFile.Entry]) -> some View {
        ForEach(entries.prefix(Self.maximumRows), content: row)
        if entries.count > Self.maximumRows {
            Text("\(entries.count - Self.maximumRows) autres lignes. Utilisez la recherche pour les trouver.").font(.callout).foregroundStyle(.secondary)
        }
    }

    private var saveBar: some View {
        VStack(spacing: 0) {
            Divider()
            HStack(spacing: 12) {
                Text("Modifications non enregistrées. macOS demandera votre mot de passe.").font(.callout).foregroundStyle(.secondary)
                Spacer(minLength: 8)
                Button("Abandonner") { if let saved { draft = saved } }
                Button(settings.isDryRun ? "Simuler" : "Enregistrer") { Task { await save() } }.prominent().disabled(state.isBusy)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .background(.bar)
    }

    private func header(of profile: HostsFile.Profile) -> some View {
        HStack {
            Text(profile.name)
            Spacer()
            Button("Supprimer le profil", systemImage: "trash") { pendingProfile = profile }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .accessibilityLabel("Supprimer le profil", of: profile.name)
            Toggle(profile.name, isOn: Binding { profile.isEnabled } set: { draft.setEnabled($0, profile.entries) })
                .toggleStyle(.switch)
                .controlSize(.small)
                .tint(.brand)
                .labelsHidden()
        }
        .padding(.vertical, 4)
    }

    private func row(for entry: HostsFile.Entry) -> some View {
        HStack(spacing: 10) {
            Text(entry.address).frame(width: 150, alignment: .leading).textSelection(.enabled)
            Text(entry.names.joined(separator: " ")).truncationMode(.tail).textSelection(.enabled)
            Spacer(minLength: 8)
            if entry.isProtected {
                Label("Protégé", systemImage: "lock.fill")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .help("macOS a besoin de cette ligne pour fonctionner")
            } else {
                Button("Supprimer", systemImage: "trash") { draft.remove([entry]) }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Supprimer", of: entry.names.joined(separator: " "))
                Toggle(entry.names[0], isOn: Binding { entry.isEnabled } set: { draft.setEnabled($0, [entry]) })
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .tint(.brand)
                    .labelsHidden()
            }
        }
        .font(.callout.monospaced())
        .foregroundStyle(entry.isEnabled ? .primary : .secondary)
        .lineLimit(1)
        .padding(.vertical, 2)
    }

    private func matches(_ entry: HostsFile.Entry) -> Bool {
        search.isEmpty || entry.address.hasPrefix(search) || entry.names.contains { $0.localizedCaseInsensitiveContains(search) }
    }

    private func load() async {
        do {
            let hosts = try await state.configuration.hosts()
            saved = hosts
            draft = hosts
        } catch {
            state.report(error)
        }
    }

    private func save() async {
        guard let saved else { return }
        let updated = draft
        let detail = summary(from: saved, to: updated)
        let isSaved = await state.performOrSimulate(
            .hosts, detail, title: "Modification du fichier hosts...", simulation: "Le fichier hosts serait modifié après sauvegarde."
        ) {
            try await state.configuration.replace(saved, with: updated, detail: detail, dryRun: false)
        }
        if isSaved { await load() }
    }

    private func summary(from old: HostsFile, to new: HostsFile) -> String {
        let (before, after) = (names(in: old), names(in: new))
        let added = after.subtracting(before).sorted().map { "+ " + $0 }
        let removed = before.subtracting(after).sorted().map { "- " + $0 }
        let changes = added + removed
        return changes.isEmpty ? String(localized: "Lignes désactivées ou profils modifiés") : changes.prefix(5).joined(separator: ", ")
    }

    private func names(in file: HostsFile) -> Set<String> {
        Set(file.entries.filter(\.isEnabled).flatMap(\.names))
    }
}

private struct HostsAdditionView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var profile = ""
    let profiles: [String]
    let add: (HostsFile.Additions, String?) -> Void

    var body: some View {
        let additions = HostsFile.additions(from: text)
        VStack(alignment: .leading, spacing: 14) {
            Text("Ajouter des lignes").font(.headline)
            Text("Une adresse puis un ou plusieurs noms par ligne. Pour bloquer un site, utilisez l'adresse 0.0.0.0.").font(.callout).foregroundStyle(.secondary)
            TextEditor(text: $text)
                .font(.body.monospaced())
                .scrollContentBackground(.hidden)
                .padding(8)
                .card(cornerRadius: 8)
                .frame(height: 170)
                .accessibilityLabel("Lignes à ajouter")
            if let rejected = additions.rejected.first {
                Label("Ligne refusée : \(rejected)", systemImage: "exclamationmark.triangle.fill").font(.callout).foregroundStyle(.critical).lineLimit(1)
            }
            HStack {
                TextField("Profil (facultatif)", text: $profile).textFieldStyle(.roundedBorder)
                if !profiles.isEmpty {
                    Menu("Choisir") { ForEach(profiles, id: \.self) { name in Button(name) { profile = name } } }.fixedSize()
                }
            }
            HStack {
                Spacer()
                Button("Annuler") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Ajouter") {
                    add(additions, profile.isEmpty ? nil : profile)
                    dismiss()
                }
                .prominent()
                .disabled(additions.lines.isEmpty || !additions.rejected.isEmpty || !(profile.isEmpty || HostsFile.isValid(profileName: profile)))
            }
        }
        .padding(20)
        .frame(width: 520)
    }
}
