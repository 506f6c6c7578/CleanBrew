import SwiftUI

struct ActivityView: View {
    private enum Tab: String, CaseIterable, Identifiable {
        case history = "Historique"
        case quarantine = "Quarantaine"

        var id: Self { self }
    }

    @State private var tab = Tab.history

    var body: some View {
        VStack(spacing: 0) {
            SectionBar(tabs: Tab.allCases, selection: $tab, title: \.rawValue) { EmptyView() }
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
