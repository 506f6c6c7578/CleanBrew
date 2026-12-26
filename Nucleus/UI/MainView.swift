import NucleusCore
import SwiftUI

struct MainView: View {
    @Environment(AppState.self) private var state
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        @Bindable var state = state
        @Bindable var presenter = state.updates.presenter

        NavigationSplitView {
            VStack(spacing: 0) {
                Sidebar()
                SidebarStatus()
            }
            .navigationSplitViewColumnWidth(min: 220, ideal: 240, max: 300)
        } detail: {
            VStack(spacing: 0) {
                content
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .scrollContentBackground(.hidden)
                    .slides(along: .vertical, position: state.section.position)
                    .background(.canvas)
                VStack(spacing: 0) {
                    if state.section.showsStorageBar { StorageStatusBar().appears(from: .bottom) }
                }
                .animates(state.section.showsStorageBar)
            }
            .frame(minWidth: 760, minHeight: 600)
            .navigationTitle(state.section.title)
            .toolbarBackground(.hidden, for: .windowToolbar)
        }
        .loading(state.activity)
        .toolbar {
            ToolbarItemGroup {
                Button { state.isSearching = true } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "magnifyingglass")
                        Text("⌘K").foregroundStyle(.secondary)
                    }
                }
                .help("Rechercher une section, une application ou un paquet")
                .accessibilityLabel("Rechercher partout")
                Capsule()
                    .fill(.tertiary)
                    .frame(width: 1, height: 16)
                    .accessibilityHidden(true)
                Button("Actualiser", systemImage: "arrow.clockwise") { Task { await state.refresh() } }
                    .help("Actualiser les applications et Homebrew")
                    .disabled(state.isLoading || state.isCleaning)
            }
        }
        .alert(item: $state.alert) { alert in
            Alert(title: Text(alert.title), message: Text(alert.message))
        }
        .sheet(isPresented: $state.isSearching) { GlobalSearchView() }
        .sheet(isPresented: $state.isShowingAccessGuide) { FullDiskAccessGuide() }
        .sheet(isPresented: $presenter.isPresented) { UpdateView(presenter: state.updates.presenter) }
        .onChange(of: state.opensReleaseNotes, initial: true) { _, isRequested in
            guard isRequested else { return }
            state.opensReleaseNotes = false
            openWindow(id: WindowIdentifier.releaseNotes)
        }
        .buttonBorderShape(.capsule)
    }

    @ViewBuilder
    private var content: some View {
        switch state.section {
        case .uninstaller: ApplicationsView()
        case .orphans: OrphansView()
        case .associations: AssociationsView()
        case .launchItems: LaunchItemsView()
        case .extensions: ExtensionsAndFontsView()
        case .storage: StorageView()
        case .network: NetworkView()
        case .spotlight: SpotlightView()
        case .packages: HomebrewContainer { PackagesView() }
        case .dependencies: HomebrewContainer { DependenciesView() }
        case .services: HomebrewContainer { ServicesAndTapsView() }
        case .profiles: HomebrewContainer { ProfilesView() }
        case .privacy: PrivacyView()
        case .integrity: IntegrityView()
        case .activity: ActivityView()
        case .settings: SettingsView()
        case .help: HelpView()
        case .about: AboutView()
        }
    }
}

private struct Sidebar: View {
    @Environment(AppState.self) private var state
    @Environment(OrphansModel.self) private var orphans
    @Environment(LaunchItemsModel.self) private var launchItems

    var body: some View {
        ScrollViewReader { proxy in
            List(selection: Binding { state.section } set: { state.section = $0 ?? state.section }) {
                ForEach(AppSectionGroup.allCases) { group in
                    Section {
                        ForEach(group.sections, content: row)
                    } header: {
                        Text(group.rawValue).font(.caption.weight(.semibold)).textCase(.uppercase)
                    }
                }
                Section {
                    row(for: .settings)
                    row(for: .help)
                    row(for: .about)
                }
            }
            .onChange(of: state.section) { _, section in
                proxy.scrollTo(section, anchor: section == AppSection.allCases.first ? .center : nil)
            }
        }
    }

    private func row(for section: AppSection) -> some View {
        Label {
            Text(section.title)
        } icon: {
            SidebarIcon(symbol: section.symbol)
        }
        .badge(badge(for: section))
        .help(section.summary)
        .tag(section)
    }

    private func badge(for section: AppSection) -> Int {
        switch section {
        case .uninstaller: state.removedApplications.count
        case .orphans: orphans.cleanup.items.count
        case .launchItems: launchItems.items.count
        case .packages: state.inventory.outdated.count
        default: 0
        }
    }
}

private struct SidebarIcon: View {
    @Environment(\.backgroundProminence) private var prominence
    let symbol: String

    var body: some View {
        Image(systemName: symbol).foregroundStyle(prominence == .increased ? Color.primary : .brandSoft)
    }
}
