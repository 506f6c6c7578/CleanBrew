import SwiftUI

struct MenuBarContent: View {
    @Environment(AppState.self) private var state

    var body: some View {
        if state.removedApplications.isEmpty {
            Text("Aucune application supprimée récemment")
        } else {
            Section("Résidus à examiner") {
                ForEach(state.removedApplications) { app in
                    Button("Examiner \(app.identity.displayName)...") { state.reviewRemoval(app) }
                }
            }
        }
        if !state.inventory.outdated.isEmpty {
            Button("Mises à jour Homebrew (\(state.inventory.outdated.count))") { open(.homebrew) }
        }
        if let offer = state.updates.offer {
            Button(offer.menuTitle, action: state.acceptUpdateOffer)
        }
        Divider()
        Button("Ouvrir CleanBrew") { open(state.section) }
        Button("Quitter CleanBrew") { NSApplication.shared.terminate(nil) }
    }

    private func open(_ section: AppSection) {
        state.section = section
        state.openMainWindow()
    }
}
