import NucleusCore
import SwiftUI

struct CommandLineToolRow: View {
    static let isAvailable = tool.isAvailable
    private static let tool = CommandLineToolInstaller(application: Bundle.main.bundleURL)

    @Environment(AppState.self) private var state
    @State private var link: URL?

    var body: some View {
        LabeledContent {
            Button(link == nil ? "Installer" : "Retirer") { Task { await toggle() } }
        } label: {
            Text("Commande \(CommandLineCommand.program)")
            if let link {
                Text(link.path).font(.technical)
            } else {
                Text("Analysez et nettoyez votre Mac depuis le terminal ou vos scripts.")
            }
        }
        .onAppear { link = Self.tool.installedLink }
    }

    private func toggle() async {
        let subject = link == nil ? String(localized: "Installation") : String(localized: "Retrait")
        await state.track(.commandLine, subject) { _ in
            if link == nil { try await Self.tool.install() } else { try await Self.tool.uninstall() }
        }
        link = Self.tool.installedLink
    }
}
