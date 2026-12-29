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
            .overlay(alignment: .bottomTrailing) { ToastStack() }
            .toolbar { ToolbarItem(placement: .navigation) { HistoryButtons() } }
            .navigationTitle(Text(state.section.title))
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
        .blursBehindModals()
        .alert(item: $state.alert) { alert in
            Alert(title: alert.title, message: alert.message)
        }
        .sheet(isPresented: $state.isSearching) { GlobalSearchView() }
        .sheet(isPresented: $state.isShowingAccessGuide) { FullDiskAccessGuide() }
        .sheet(isPresented: $presenter.isPresented) { UpdateView(presenter: state.updates.presenter) }
        .onChange(of: state.page, initial: true) { state.recordPage() }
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
        case .overview: OverviewView()
        case .uninstaller: ApplicationsView()
        case .orphans: OrphansView()
        case .compatibility: CompatibilityView()
        case .associations: AssociationsView()
        case .storage: StorageView()
        case .diskMap: DiskMapView()
        case .duplicates: DuplicatesView()
        case .backups: BackupsView()
        case .launchItems: LaunchItemsView()
        case .processes: ProcessesView()
        case .crashes: CrashesView()
        case .network: NetworkView()
        case .battery: BatteryView()
        case .extensions: ExtensionsAndFontsView()
        case .spotlight: SpotlightView()
        case .keyboardCleaning: KeyboardCleaningView()
        case .packages: HomebrewContainer { PackagesView() }
        case .dependencies: HomebrewContainer { DependenciesView() }
        case .services: HomebrewContainer { ServicesAndTapsView() }
        case .profiles: HomebrewContainer { ProfilesView() }
        case .repositories: RepositoriesView()
        case .environment: EnvironmentView()
        case .hosts: HostsView()
        case .keys: KeysView()
        case .protection: ProtectionView()
        case .privacy: PrivacyView()
        case .integrity: IntegrityView()
        case .metadata: MetadataView()
        case .activity: ActivityView()
        case .settings: SettingsView()
        case .help: HelpView()
        case .about: AboutView()
        }
    }
}

private struct HistoryButtons: View {
    @Environment(AppState.self) private var state

    var body: some View {
        ControlGroup {
            Button("Page précédente", systemImage: "chevron.left", action: state.goBack)
                .help("Page précédente (⌘[)")
                .disabled(!state.canGoBack)
            Button("Page suivante", systemImage: "chevron.right", action: state.goForward)
                .help("Page suivante (⌘])")
                .disabled(!state.canGoForward)
        }
        .controlGroupStyle(.navigation)
    }
}

private struct Sidebar: View {
    @Environment(AppState.self) private var state
    @Environment(SettingsStore.self) private var settings
    @Environment(OrphansModel.self) private var orphans
    @Environment(LaunchItemsModel.self) private var launchItems
    @Environment(ScanModel<Review>.self) private var review
    @State private var clickedSection: AppSection?

    var body: some View {
        ScrollViewReader { proxy in
            List(selection: Binding(get: { state.section }, set: select)) {
                Section { row(for: .overview) }
                ForEach(AppSectionGroup.allCases) { group in
                    let sections = group.sections.filter(settings.isVisible)
                    if !sections.isEmpty {
                        Section(isExpanded: Binding { settings.isExpanded(group) } set: { settings.setExpanded($0, group) }) {
                            ForEach(sections, content: row)
                        } header: {
                            Text(group.title).font(.caption.weight(.semibold)).textCase(.uppercase)
                        }
                    }
                }
                Section {
                    row(for: .settings)
                    row(for: .help)
                    row(for: .about)
                } header: {
                    VStack { Divider() }.padding(.trailing, 12).accessibilityHidden(true)
                }
            }
            .mask { ScrollEdgeFade() }
            .onChange(of: state.section, initial: true) {
                if let group = AppSectionGroup.allCases.first(where: { $0.sections.contains(state.section) }), !settings.isExpanded(group) {
                    settings.setExpanded(true, group)
                }
                if clickedSection != state.section { reveal(state.section, proxy) }
                clickedSection = nil
            }
            .onGeometryChange(for: CGFloat.self, of: \.size.height) { _ in reveal(state.section, proxy) }
        }
    }

    private func select(_ section: AppSection?) {
        guard let section, section != state.section else { return }
        clickedSection = section
        state.section = section
    }

    private func reveal(_ section: AppSection, _ proxy: ScrollViewProxy) {
        proxy.scrollTo(section, anchor: section == AppSection.allCases.first ? .center : nil)
    }

    private func row(for section: AppSection) -> some View {
        Label {
            Text(section.title)
        } icon: {
            SidebarIcon(symbol: section.symbol)
        }
        .badge(badge(for: section))
        .help(Text(section.summary))
        .tag(section)
    }

    private func badge(for section: AppSection) -> Int {
        switch section {
        case .overview: review.value?.findings.count { settings.isVisible($0.subject.page.section) } ?? 0
        case .uninstaller: state.removedApplications.count
        case .orphans: orphans.cleanup.items.count
        case .launchItems: launchItems.items.count
        case .packages: state.inventory.outdated.count
        default: 0
        }
    }
}

private struct ScrollEdgeFade: View {
    private static let height: CGFloat = 10

    var body: some View {
        VStack(spacing: 0) {
            LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: Self.height)
            Rectangle()
        }
        .padding(.top, -Self.height / 2)
    }
}

private struct SidebarIcon: View {
    @Environment(\.backgroundProminence) private var prominence
    let symbol: String

    var body: some View {
        Image(systemName: symbol).foregroundStyle(prominence == .increased ? Color.primary : .brandSoft)
    }
}
