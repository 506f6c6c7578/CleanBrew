import SwiftUI

struct ActivityView: View {
    private enum Tab: String, CaseIterable, Identifiable {
        case history
        case quarantine

        var id: Self { self }

        var title: LocalizedStringResource {
            switch self {
            case .history: "Historique"
            case .quarantine: "Quarantaine"
            }
        }
    }

    @State private var tab = Tab.history

    var body: some View {
        VStack(spacing: 0) {
            SectionBar(tabs: Tab.allCases, selection: $tab, title: \.title) { EmptyView() }
            Group {
                switch tab {
                case .history: HistoryView()
                case .quarantine: QuarantineView()
                }
            }
            .slides(along: .horizontal, position: tab.position)
        }
    }
}
