import NucleusCore
import ServiceManagement
import SwiftUI

enum SettingsTab: String, CaseIterable, Identifiable {
    case general
    case sections
    case exclusions

    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .general: "Général"
        case .sections: "Rubriques"
        case .exclusions: "Exclusions"
        }
    }
}

struct SettingsView: View {
    @Environment(AppState.self) private var state

    var body: some View {
        @Bindable var state = state

        VStack(spacing: 0) {
            SectionBar(tabs: SettingsTab.allCases, selection: $state.settingsTab, title: \.title) { EmptyView() }
            Group {
                switch state.settingsTab {
                case .general: GeneralSettingsView()
                case .sections: VisibleSectionsView()
                case .exclusions: ExclusionsView()
                }
            }
            .slides(along: .horizontal, position: state.settingsTab.position)
        }
    }
}

private struct GeneralSettingsView: View {
    @Environment(AppState.self) private var state
    @Environment(SettingsStore.self) private var settings
    @Environment(\.openURL) private var openURL
    @State private var opensAtLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        @Bindable var settings = settings

        Form {
            Section("Apparence") {
                Picker("Thème", selection: $settings.theme) {
                    ForEach(AppTheme.allCases) { Text($0.title).tag($0) }
                }
            }
            Section("Langue") {
                Picker("Langue de Nucleus", selection: $settings.language) {
                    Text("Langue du Mac").tag(AppLanguage?.none)
                    Divider()
                    ForEach(AppLanguage.allCases) { Text(verbatim: $0.name).tag(AppLanguage?.some($0)) }
                }
                if settings.needsRelaunchForLanguage {
                    LabeledContent("La nouvelle langue s'affichera au prochain lancement.") {
                        Button("Relancer Nucleus", action: state.relaunch)
                    }
                }
            }
            Section("Suppression") {
                Toggle(isOn: $settings.isDryRun) {
                    Text("Mode simulation")
                    Text("Affiche ce qui serait supprimé, sans rien modifier.")
                }
                Toggle(isOn: $settings.usesHomebrewZap) {
                    Text("Laisser Homebrew supprimer les fichiers résiduels")
                    Text("Déconseillé (option --zap). Homebrew supprimerait aussi les fichiers que vous décochez, sans restauration possible. Nucleus s'en charge déjà avec la Corbeille.")
                }
            }
            .tint(.brand)
            Section("Surveillance") {
                Toggle(isOn: $settings.watchesRemovals) {
                    Text("Surveiller depuis la barre des menus")
                    Text("Propose un nettoyage quand une application est supprimée depuis le Finder et signale les nouveaux programmes de démarrage. Fermer la fenêtre ne quitte pas Nucleus.")
                }
                Toggle(isOn: $settings.remindsProjects) {
                    Text("Rappeler les projets inactifs")
                    Text("Une fois par semaine, signale les dépendances des projets non modifiés depuis trois mois. Rien n'est supprimé sans vous.")
                }
                .disabled(!settings.watchesRemovals)
                Picker(selection: $settings.reviewSchedule) {
                    ForEach(CheckSchedule.allCases) { Text($0.title).tag($0) }
                } label: {
                    Text("Refaire le Bilan")
                    Text("Nucleus lit l'état de votre Mac sans rien modifier et vous prévient seulement si un nouveau point demande votre attention.")
                }
                .disabled(!settings.watchesRemovals)
                if state.isBrewInstalled {
                    Picker(selection: $settings.packageSchedule) {
                        ForEach(CheckSchedule.allCases) { Text($0.title).tag($0) }
                    } label: {
                        Text("Rechercher les mises à jour Homebrew")
                        Text("Met à jour Homebrew et la liste des nouvelles versions, puis vous prévient si des paquets sont concernés. Aucun paquet n'est mis à jour sans vous.")
                        if settings.isDryRun, settings.packageSchedule != .never { Text("En pause pendant le mode simulation.") }
                    }
                    .disabled(!settings.watchesRemovals)
                }
                Toggle(isOn: Binding { opensAtLogin } set: { setOpensAtLogin($0) }) {
                    Text("Ouvrir Nucleus à la connexion")
                }
                Picker(selection: $settings.opensReducedAtLogin) {
                    Text("Réduit").tag(true)
                    Text("Avec sa fenêtre").tag(false)
                } label: {
                    Text("Au démarrage du Mac, ouvrir Nucleus")
                    if settings.opensReducedAtLogin {
                        Text(settings.watchesRemovals ? "Nucleus reste dans la barre des menus, sans ouvrir de fenêtre." : "La fenêtre de Nucleus est réduite dans le Dock.")
                    }
                }
                .disabled(!opensAtLogin)
            }
            .tint(.brand)
            Section("Autorisations") {
                LabeledContent("Accès complet au disque") {
                    if state.hasFullDiskAccess {
                        Label("Autorisé", systemImage: "checkmark.circle.fill").foregroundStyle(.safe)
                    } else {
                        Button("Autoriser...") { state.isShowingAccessGuide = true }
                    }
                }
                LabeledContent("Notifications") {
                    Button("Tester") { Task { await testNotification() } }
                }
                LabeledContent("Homebrew", value: state.brew.executable?.path ?? String(localized: "Introuvable"))
            }
            if FinderExtensionRow.isAvailable { Section("Finder") { FinderExtensionRow() } }
            if CommandLineToolRow.isAvailable {
                Section("Terminal") {
                    CommandLineToolRow()
                    LabeledContent("Liste des commandes") {
                        Button("Afficher") { state.show(HelpTab.terminal) }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .onChange(of: [settings.watchesRemovals, settings.remindsProjects]) { state.updateWatcher() }
        .onChange(of: [settings.reviewSchedule, settings.packageSchedule]) { state.updateWatcher() }
    }

    private func testNotification() async {
        guard await !state.testNotification() else { return }
        state.alert = AlertContent(
            title: "Notifications désactivées",
            message: "Activez-les pour Nucleus dans Réglages Système > Notifications, puis relancez le test."
        )
        RemovalNotifier.settings.map { openURL($0) }
    }

    private func setOpensAtLogin(_ isEnabled: Bool) {
        do {
            if isEnabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            state.report(error)
        }
        opensAtLogin = SMAppService.mainApp.status == .enabled
    }
}

private struct VisibleSectionsView: View {
    @Environment(SettingsStore.self) private var settings

    var body: some View {
        Form {
            Section {
                EmptyView()
            } footer: {
                Text("Masquez ce qui ne vous sert pas. Les rubriques masquées disparaissent de la barre latérale, de l'aide et de la recherche.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            ForEach(AppSectionGroup.allCases) { group in
                Section {
                    ForEach(group.sections) { section in
                        Toggle(isOn: binding(for: section)) {
                            Label { Text(section.title) } icon: { Image(systemName: section.symbol).foregroundStyle(.brandSoft) }
                        }
                    }
                } header: {
                    Toggle(sources: group.sections.map(binding), isOn: \.self) { Text(group.title) }.toggleStyle(.checkbox)
                }
            }
            .tint(.brand)
        }
        .formStyle(.grouped)
    }

    private func binding(for section: AppSection) -> Binding<Bool> {
        Binding { settings.isVisible(section) } set: { settings.setVisible($0, section) }
    }
}

private struct ExclusionsView: View {
    @Environment(SettingsStore.self) private var settings
    @State private var input = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Nucleus ne propose et ne supprime jamais ces éléments. Indiquez un identifiant (com.editeur.app), un nom de dossier ou un chemin.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 16)
                .padding(.top, 14)
            HStack {
                TextField("Nouvelle exclusion", text: $input).textFieldStyle(.roundedBorder).onSubmit(add)
                Button("Ajouter", action: add).disabled(ExclusionRule(input) == nil)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            List(settings.exclusions) { rule in
                HStack {
                    Text(rule.value).font(.body.monospaced()).lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Button("Retirer", systemImage: "minus.circle") { settings.removeExclusion(rule) }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                        .accessibilityLabel("Retirer", of: rule.value)
                }
            }
            .listStyle(.inset)
            .overlay {
                if settings.exclusions.isEmpty { EmptyStateView(title: "Aucune exclusion", symbol: "hand.raised") }
            }
        }
    }

    private func add() {
        if settings.addExclusion(input) { input = "" }
    }
}
