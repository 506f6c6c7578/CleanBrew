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

struct ServicesAndTapsView: View {
    private enum Tab: String, CaseIterable, Identifiable {
        case services = "Services"
        case taps = "Dépôts tiers"

        var id: Self { self }
    }

    @State private var tab = Tab.services

    var body: some View {
        VStack(spacing: 0) {
            SectionBar(tabs: Tab.allCases, selection: $tab, title: \.rawValue) { EmptyView() }
            Group {
                switch tab {
                case .services: ServicesView()
                case .taps: TapsView()
                }
            }
            .slides(along: .horizontal, position: tab.position)
        }
    }
}
