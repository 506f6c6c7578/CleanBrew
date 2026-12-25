import CleanBrewCore
import ServiceManagement
import SwiftUI

enum SettingsTab: String, CaseIterable, Identifiable {
    case general = "Général"
    case exclusions = "Exclusions"
    case history = "Historique"

    static let storageKey = "settingsTab"

    var id: Self { self }
}

struct SettingsView: View {
    @AppStorage(SettingsTab.storageKey) private var tab = SettingsTab.general

    var body: some View {
        VStack(spacing: 0) {
            SectionBar(tabs: SettingsTab.allCases, selection: $tab, title: \.rawValue) { EmptyView() }
            switch tab {
            case .general: GeneralSettingsView()
            case .exclusions: ExclusionsView()
            case .history: HistoryView()
            }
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
            Section("Suppression") {
                Toggle(isOn: $settings.isDryRun) {
                    Text("Mode simulation")
                    Text("Affiche ce qui serait supprimé, sans rien modifier.")
                }
                Toggle(isOn: $settings.usesHomebrewZap) {
                    Text("Laisser Homebrew supprimer les fichiers résiduels")
                    Text("Déconseillé (option --zap). Homebrew supprimerait aussi les fichiers que vous décochez, sans restauration possible. CleanBrew s'en charge déjà avec la Corbeille.")
                }
            }
            Section("Surveillance") {
                Toggle(isOn: $settings.watchesRemovals) {
                    Text("Surveiller depuis la barre des menus")
                    Text("Propose un nettoyage quand une application est supprimée depuis le Finder. Fermer la fenêtre ne quitte pas CleanBrew.")
                }
                Toggle(isOn: Binding { opensAtLogin } set: { setOpensAtLogin($0) }) {
                    Text("Ouvrir CleanBrew à la connexion")
                    if settings.watchesRemovals { Text("Démarre dans la barre des menus, sans ouvrir de fenêtre.") }
                }
            }
            UpdateSettingsSection(updates: state.updates)
            Section("Autorisations") {
                LabeledContent("Accès complet au disque") {
                    if state.hasFullDiskAccess {
                        Label("Autorisé", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                    } else {
                        Button("Autoriser...") { state.isShowingAccessGuide = true }
                    }
                }
                LabeledContent("Notifications") {
                    Button("Tester") { Task { await testNotification() } }
                }
                LabeledContent("Homebrew", value: state.brew.executable?.path ?? "Introuvable")
            }
        }
        .formStyle(.grouped)
        .onChange(of: settings.watchesRemovals) { state.updateWatcher() }
    }

    private func testNotification() async {
        guard await !state.testNotification() else { return }
        state.alert = AlertContent(
            title: "Notifications désactivées",
            message: "Activez-les pour CleanBrew dans Réglages Système > Notifications, puis relancez le test."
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

private struct UpdateSettingsSection: View {
    @Bindable var updates: UpdateController

    var body: some View {
        Section("Mises à jour") {
            LabeledContent {
                if updates.presenter.search == .running {
                    ProgressView().controlSize(.small)
                } else if let offer = updates.offer {
                    Button(offer.actionTitle, action: updates.acceptOffer)
                } else {
                    Button("Rechercher", action: updates.check).disabled(!updates.canCheck)
                }
            } label: {
                Text("Version \(UpdateController.currentVersion ?? "inconnue")")
                Text(status)
            }
            Toggle(isOn: $updates.checksAutomatically) {
                Text("Rechercher automatiquement")
                Text("À chaque lancement, puis toutes les 6 heures.")
            }
            .disabled(!updates.isAvailable)
            Toggle(isOn: $updates.installsAutomatically) {
                Text("Installer automatiquement")
                Text("CleanBrew redémarre seule quand sa fenêtre est fermée, jamais pendant une opération.")
            }
            .disabled(!updates.isAvailable || !updates.checksAutomatically)
        }
    }

    private var status: String {
        guard updates.isAvailable else { return "Les mises à jour ne sont pas configurées dans cette version." }
        if let offer = updates.offer { return offer.title }
        switch updates.presenter.search {
        case .running: return "Recherche en cours..."
        case .upToDate: return "CleanBrew est à jour."
        case let .failed(message): return message
        case .idle: break
        }
        guard let lastCheck = updates.lastCheck else { return "Aucune recherche effectuée" }
        return "Dernière recherche : \(lastCheck.formatted(date: .abbreviated, time: .shortened))"
    }
}

private struct ExclusionsView: View {
    @Environment(SettingsStore.self) private var settings
    @State private var input = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("CleanBrew ne propose et ne supprime jamais ces éléments. Indiquez un identifiant (com.editeur.app), un nom de dossier ou un chemin.")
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
                    Text(rule.value).font(.body.monospaced())
                    Spacer()
                    Button("Retirer", systemImage: "minus.circle") { settings.removeExclusion(rule) }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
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
