import NucleusCore
import SwiftUI

enum PackageTab: String, CaseIterable, Identifiable {
    case casks
    case formulae
    case updates

    var id: Self { self }

    var explanation: LocalizedStringResource {
        switch self {
        case .casks: "Applications avec interface installées par Homebrew, qui les appelle « casks »."
        case .formulae: "Outils en ligne de commande et leurs dépendances. Homebrew les appelle « formulae »."
        case .updates: "Une version plus récente de ces paquets est disponible."
        }
    }
}

struct PackagesView: View {
    @Environment(AppState.self) private var state
    @State private var isConfirmingMaintenance = false
    @State private var isInstalling = false
    @State private var newPackage = ""

    private var tab: PackageTab { state.packageTab }
    private var search: String { state.packageSearch }

    var body: some View {
        @Bindable var state = state

        VStack(spacing: 0) {
            SectionBar(tabs: PackageTab.allCases, selection: $state.packageTab, title: title) {
                Button("Installer...") { isInstalling = true }
                    .disabled(state.isBusy)
                Button("Tout mettre à jour et nettoyer...") { isConfirmingMaintenance = true }
                    .prominent()
                    .disabled(state.isBusy)
            }
            list
                .frame(maxHeight: .infinity)
                .slides(along: .horizontal, position: tab.position)
                .loading(state.isLoading ? Activity(title: "Lecture de Homebrew...") : nil)
        }
        .searchable(text: $state.packageSearch, prompt: "Nom du paquet")
        .toolbar { toolbar }
        .confirmationDialog("Tout mettre à jour et nettoyer ?", isPresented: $isConfirmingMaintenance) {
            Button("Mettre à jour et nettoyer") { state.perform([.update, .upgradeAll, .cleanup]) }
            Button("Annuler", role: .cancel) {}
        } message: {
            Text("Homebrew recherchera les nouvelles versions, mettra à jour tous les paquets, puis videra son cache.")
        }
        .alert("Installer un paquet", isPresented: $isInstalling) {
            TextField("Nom exact, par exemple firefox", text: $newPackage)
            Button("Application") { install(.cask) }
            Button("Outil") { install(.formula) }
            Button("Annuler", role: .cancel) { newPackage = "" }
        } message: {
            Text("Indiquez le nom utilisé par Homebrew, visible sur formulae.brew.sh.")
        }
    }

    @ViewBuilder
    private var list: some View {
        switch tab {
        case .casks: packageList(state.inventory.casks)
        case .formulae: packageList(state.inventory.formulae)
        case .updates: packageList(state.inventory.outdated)
        }
    }

    @ViewBuilder
    private func packageList(_ packages: [BrewPackage]) -> some View {
        let matches = filtered(packages)
        if matches.isEmpty, !search.isEmpty {
            EmptySearchView(search: Binding { search } set: { state.packageSearch = $0 })
        } else if matches.isEmpty, !state.isLoading {
            EmptyStateView(
                title: tab == .updates ? updatesTitle : "Aucun paquet",
                symbol: tab == .updates ? "checkmark.circle" : "shippingbox",
                message: tab == .updates ? lastUpdate : nil
            )
        } else {
            PackageList(packages: matches, explanation: explanation)
        }
    }

    private var explanation: LocalizedStringResource {
        guard tab == .updates, let date = state.lastHomebrewUpdate else { return tab.explanation }
        return "Une version plus récente de ces paquets est disponible. Dernière recherche : \(date.formatted(date: .abbreviated, time: .shortened))."
    }

    private var updatesTitle: LocalizedStringResource {
        state.isPackageListStale ? "Aucune mise à jour connue" : "Tout est à jour"
    }

    private var lastUpdate: LocalizedStringResource {
        guard let date = state.lastHomebrewUpdate else {
            return "La date de la dernière recherche est inconnue. Lancez-en une depuis la barre d'outils."
        }
        return "Dernière recherche : \(date.formatted(date: .abbreviated, time: .shortened)). Vous pouvez la relancer depuis la barre d'outils."
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItemGroup {
            Group {
                Button("Rechercher les mises à jour", systemImage: "arrow.down.circle") { state.perform([.update]) }
                    .help("Lancer brew update")
                Button("Diagnostic", systemImage: "stethoscope") { state.perform([.doctor]) }
                    .help("Lancer brew doctor")
                Button("Nettoyer le cache", systemImage: "trash") { state.perform([.cleanup]) }
                    .help("Lancer brew cleanup --prune=all")
            }
            .disabled(state.isBusy)
        }
    }

    private func install(_ kind: BrewPackage.Kind) {
        state.perform([.install(kind, token: newPackage.trimmingCharacters(in: .whitespaces))])
        newPackage = ""
    }

    private func title(of tab: PackageTab) -> LocalizedStringResource {
        switch tab {
        case .casks: "Applications (\(state.inventory.casks.count))"
        case .formulae: "Outils (\(state.inventory.formulae.count))"
        case .updates: "Mises à jour (\(state.inventory.outdated.count))"
        }
    }

    private func filtered(_ packages: [BrewPackage]) -> [BrewPackage] {
        guard !search.isEmpty else { return packages }
        return packages.filter {
            $0.token.localizedCaseInsensitiveContains(search) || $0.name.localizedCaseInsensitiveContains(search)
        }
    }
}

private struct PackageList: View {
    @Environment(AppState.self) private var state
    @State private var pendingRemoval: BrewPackage?
    let packages: [BrewPackage]
    let explanation: LocalizedStringResource

    var body: some View {
        List {
            if !packages.isEmpty { ListExplanation(text: explanation) }
            ForEach(packages) { package in
                PackageRow(package: package) { remove(package) }
            }
        }
        .listStyle(.inset)
        .confirmationDialog(
            "Désinstaller \(pendingRemoval?.name ?? "") ?",
            isPresented: Binding { pendingRemoval != nil } set: { if !$0 { pendingRemoval = nil } },
            presenting: pendingRemoval
        ) { package in
            Button("Désinstaller", role: .destructive) {
                state.perform([.uninstall(package, zap: false, force: false)])
            }
            Button("Annuler", role: .cancel) {}
        } message: { package in
            Text(warning(for: package))
        }
    }

    private func remove(_ package: BrewPackage) {
        if let app = state.applications.first(where: { package.provides($0.identity) }) {
            state.review(app, isRemoved: false)
        } else {
            pendingRemoval = package
        }
    }

    private func warning(for package: BrewPackage) -> LocalizedStringResource {
        let dependents = state.inventory.formulae.filter { $0.dependencies.contains(package.token) }.map(\.name)
        guard !dependents.isEmpty else { return "Homebrew supprimera ce paquet sans passer par la Corbeille." }
        return "Homebrew refusera probablement : utilisé par \(dependents.joined(separator: ", "))."
    }
}

private struct PackageRow: View {
    @Environment(AppState.self) private var state
    let package: BrewPackage
    let onRemove: () -> Void

    var body: some View {
        ItemRow(icon: icon, title: package.name) {
            if package.isPinned { Badge(text: "Épinglé", color: .brandSoft) }
            if package.isDeprecated { Badge(text: "Obsolète", color: .critical) }
            if !package.isInstalledOnRequest { Badge(text: "Dépendance", color: .secondary) }
        } detail: {
            if let summary = package.summary { Text(summary) }
        } trailing: {
            Text(package.isOutdated ? "\(package.installedVersion) → \(package.latestVersion)" : package.installedVersion)
                .font(.callout.monospacedDigit())
                .foregroundStyle(package.isOutdated ? AnyShapeStyle(.caution) : AnyShapeStyle(.secondary))
                .lineLimit(1)
            if package.isOutdated, !package.isPinned {
                Button("Mettre à jour") { state.perform([.upgrade(package)]) }
                    .disabled(state.isBusy)
                    .accessibilityLabel("Mettre à jour", of: package.name)
            }
            Menu("Actions", systemImage: "ellipsis.circle") {
                if let homepage = package.homepage { Link("Site web", destination: homepage) }
                Button("Désinstaller...", role: .destructive, action: onRemove).disabled(state.isBusy)
            }
            .labelStyle(.iconOnly)
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityLabel("Actions", of: package.name)
        }
    }

    private var icon: RowIcon {
        let application = package.applicationPaths.first(where: FileInspector.exists)
        return application.map { .file(URL(filePath: $0)) } ?? .symbol(package.kind == .cask ? "shippingbox" : "terminal")
    }
}
