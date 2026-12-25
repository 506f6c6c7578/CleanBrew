import CleanBrewCore
import SwiftUI

struct MainView: View {
    @Environment(AppState.self) private var state

    var body: some View {
        @Bindable var state = state
        @Bindable var presenter = state.updates.presenter

        NavigationSplitView {
            List(AppSection.allCases, selection: Binding { state.section } set: { state.section = $0 ?? state.section }) { section in
                Label(section.title, systemImage: section.symbol)
                    .badge(badge(for: section))
            }
            .safeAreaInset(edge: .bottom, spacing: 0) { SidebarStatus() }
            .navigationSplitViewColumnWidth(min: 200, ideal: 220, max: 280)
        } detail: {
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .navigationTitle(state.section.title)
        }
        .loading(state.activity)
        .toolbar {
            ToolbarItem {
                Button("Actualiser", systemImage: "arrow.clockwise") { Task { await state.refresh() } }
                    .help("Actualiser les applications et Homebrew")
                    .disabled(state.isLoading || state.isCleaning)
            }
        }
        .alert(item: $state.alert) { alert in
            Alert(title: Text(alert.title), message: Text(alert.message))
        }
        .sheet(isPresented: $state.isShowingAccessGuide) { FullDiskAccessGuide() }
        .sheet(item: $state.releaseNotes) { ReleaseNotesView(notes: $0) }
        .sheet(isPresented: $presenter.isPresented) { UpdateView(presenter: state.updates.presenter) }
        .frame(minWidth: 960, minHeight: 560)
    }

    @ViewBuilder
    private var content: some View {
        switch state.section {
        case .applications: ApplicationsView()
        case .homebrew: HomebrewView()
        case .maintenance: MaintenanceView()
        case .settings: SettingsView()
        }
    }

    private func badge(for section: AppSection) -> Int {
        switch section {
        case .applications: state.removedApplications.count
        case .homebrew: state.inventory.outdated.count
        case .maintenance, .settings: 0
        }
    }
}
