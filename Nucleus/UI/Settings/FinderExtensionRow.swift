import AppKit
import FinderSync
import SwiftUI

struct FinderExtensionRow: View {
    static let isAvailable = FileManager.default.fileExists(atPath: Bundle.main.bundleURL.appending(path: "Contents/PlugIns/NucleusFinder.appex").path)

    @State private var isEnabled = false

    var body: some View {
        LabeledContent {
            Button(isEnabled ? "Gérer..." : "Activer...", action: FIFinderSyncController.showExtensionManagementInterface)
        } label: {
            Text("Bouton dans la barre du Finder")
            Text("Compresse, extrait ou prépare les fichiers choisis dans une fenêtre du Finder. macOS demande de l'activer dans les Réglages Système.")
        }
        .onAppear(perform: update)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in update() }
    }

    private func update() {
        isEnabled = FIFinderSyncController.isExtensionEnabled
    }
}
