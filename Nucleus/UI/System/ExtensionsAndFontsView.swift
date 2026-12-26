import SwiftUI

enum ExtensionsTab: String, CaseIterable, Identifiable {
    case extensions
    case fonts

    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .extensions: "Extensions"
        case .fonts: "Polices"
        }
    }
}

struct ExtensionsAndFontsView: View {
    private static let settings = URL(string: "x-apple.systempreferences:com.apple.LoginItems-Settings.extension")

    @Environment(AppState.self) private var state
    @Environment(\.openURL) private var openURL
    @State private var fonts = FontsModel()

    var body: some View {
        @Bindable var state = state

        VStack(spacing: 0) {
            SectionBar(tabs: ExtensionsTab.allCases, selection: $state.extensionsTab, title: \.title) {
                switch state.extensionsTab {
                case .extensions:
                    Button("Réglages Système...") { Self.settings.map { openURL($0) } }
                case .fonts:
                    Button("Relancer l'analyse", systemImage: "arrow.clockwise") { Task { await fonts.scan(state) } }
                        .disabled(fonts.cleanup.isScanning || state.isCleaning)
                }
            }
            Group {
                switch state.extensionsTab {
                case .extensions: ExtensionsView()
                case .fonts: FontsView(model: fonts)
                }
            }
            .slides(along: .horizontal, position: state.extensionsTab.position)
        }
    }
}
