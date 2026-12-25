import CleanBrewCore
import SwiftUI

struct FullDiskAccessGuide: View {
    @Environment(AppState.self) private var state
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(spacing: 20) {
            AppIcon(url: Bundle.main.bundleURL, length: 72)
                .draggable(Bundle.main.bundleURL)
                .help("Glissez cette icône dans la liste des réglages")
            VStack(spacing: 6) {
                Text("Autoriser l'accès complet au disque").font(.title2.weight(.semibold))
                Text("macOS protège les données des applications. Cette autorisation permet de les mesurer et de les nettoyer.")
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            VStack(alignment: .leading, spacing: 12) {
                step(1, "Ouvrez les réglages, puis cliquez sur **Accès complet au disque**.")
                step(2, "Activez **CleanBrew**. Si l'app est absente de la liste, glissez-y l'icône ci-dessus.")
                step(3, "Relancez CleanBrew si macOS ne le propose pas.")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 10))
            HStack {
                Button("Plus tard", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button("Relancer CleanBrew", action: state.relaunch)
                Button("Ouvrir les réglages") { PermissionManager.fullDiskAccessSettings.map { openURL($0) } }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 480)
        .task {
            while !Task.isCancelled, state.needsFullDiskAccess {
                try? await Task.sleep(for: .seconds(1))
                state.updatePermissions()
            }
            if !Task.isCancelled { dismiss() }
        }
    }

    private func step(_ number: Int, _ text: LocalizedStringKey) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(number, format: .number)
                .font(.callout.weight(.semibold))
                .frame(width: 22, height: 22)
                .background(.tint.opacity(0.2), in: .circle)
            Text(text).fixedSize(horizontal: false, vertical: true)
        }
    }
}
