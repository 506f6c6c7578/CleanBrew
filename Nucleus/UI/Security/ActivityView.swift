import SwiftUI

enum ActivityTab: String, CaseIterable, Identifiable {
    case history
    case configuration
    case log
    case quarantine

    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .history: "Suppressions"
        case .configuration: "Modifications système"
        case .log: "Journal"
        case .quarantine: "Quarantaine"
        }
    }
}

struct ActivityView: View {
    @Environment(AppState.self) private var state

    var body: some View {
        @Bindable var state = state

        VStack(spacing: 0) {
            SectionBar(tabs: ActivityTab.allCases, selection: $state.activityTab, title: \.title) { EmptyView() }
            Group {
                switch state.activityTab {
                case .history: HistoryView()
                case .configuration: ConfigurationHistoryView()
                case .log: LogView()
                case .quarantine: QuarantineView()
                }
            }
            .slides(along: .horizontal, position: state.activityTab.position)
        }
    }
}
