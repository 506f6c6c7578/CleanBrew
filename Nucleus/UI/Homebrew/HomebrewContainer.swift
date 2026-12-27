import SwiftUI

struct HomebrewContainer<Content: View>: View {
    @Environment(AppState.self) private var state
    @ViewBuilder let content: Content

    var body: some View {
        if state.isBrewInstalled {
            VStack(spacing: 0) {
                content.frame(maxHeight: .infinity)
                ConsoleView(console: state.console)
            }
        } else {
            EmptyStateView(
                title: "Homebrew est introuvable",
                symbol: "mug",
                message: "Installez Homebrew depuis brew.sh, puis actualisez."
            )
        }
    }
}

enum ServicesTab: String, CaseIterable, Identifiable {
    case services
    case taps

    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .services: "Services"
        case .taps: "Dépôts tiers"
        }
    }
}

struct ServicesAndTapsView: View {
    @Environment(AppState.self) private var state

    var body: some View {
        @Bindable var state = state

        VStack(spacing: 0) {
            SectionBar(tabs: ServicesTab.allCases, selection: $state.servicesTab, title: \.title) { EmptyView() }
            Group {
                switch state.servicesTab {
                case .services: ServicesView()
                case .taps: TapsView()
                }
            }
            .slides(along: .horizontal, position: state.servicesTab.position)
        }
    }
}
