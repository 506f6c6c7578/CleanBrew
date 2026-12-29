import NucleusCore
import SwiftUI

struct ProcessLabel: View {
    let process: RunningProcess

    var body: some View {
        HStack(spacing: 10) {
            ProcessIcon(application: process.application)
            VStack(alignment: .leading, spacing: 1) {
                Text(process.name)
                if let path = process.executable?.path {
                    Text(path).help(path).font(.technical).foregroundStyle(.secondary).truncationMode(.middle)
                }
            }
            .lineLimit(1)
        }
        .padding(.vertical, 2)
    }
}

struct StopButton: View {
    let process: RunningProcess
    let isStopping: Bool
    let isDisabled: Bool
    let action: () -> Void

    var body: some View {
        if isStopping {
            ProgressView().controlSize(.small)
        } else if let protection = process.protection {
            Label("Protégé", systemImage: "lock.fill")
                .font(.caption)
                .foregroundStyle(.secondary)
                .help(Text(protection.explanation))
        } else {
            Button("Arrêter...", action: action)
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(isDisabled)
                .accessibilityLabel("Arrêter...", of: "\(process.name) (\(process.pid))")
        }
    }
}

extension View {
    func stopConfirmation<Item>(
        _ item: Binding<Item?>,
        process: KeyPath<Item, RunningProcess>,
        details: @escaping (Item) -> [LocalizedStringResource] = { _ in [] },
        stop: @escaping (Item, ProcessStopService.Method) -> Void
    ) -> some View {
        modifier(StopConfirmation(item: item, process: process, details: details, stop: stop))
    }
}

private struct StopConfirmation<Item>: ViewModifier {
    @Environment(SettingsStore.self) private var settings
    @Binding var item: Item?
    let process: KeyPath<Item, RunningProcess>
    let details: (Item) -> [LocalizedStringResource]
    let stop: (Item, ProcessStopService.Method) -> Void

    func body(content: Content) -> some View {
        content.confirmationDialog(
            "Arrêter \(item?[keyPath: process].name ?? String(localized: "ce processus")) ?",
            isPresented: Binding { item != nil } set: { if !$0 { item = nil } },
            presenting: item
        ) { item in
            Button(settings.isDryRun ? "Simuler l'arrêt" : "Arrêter") { stop(item, .terminate) }
            Button(settings.isDryRun ? "Simuler l'arrêt forcé" : "Forcer l'arrêt", role: .destructive) { stop(item, .force) }
            Button("Annuler", role: .cancel) {}
        } message: { item in
            Text(warning(for: item))
        }
    }

    private func warning(for item: Item) -> String {
        let process = item[keyPath: process]
        let membership: [LocalizedStringResource] = process.application == nil
            ? []
            : ["Ce processus fait partie de \(process.ownerName), qui peut cesser de fonctionner."]
        let consequence: LocalizedStringResource = "Un arrêt normal lui laisse le temps d'enregistrer son travail. Un arrêt forcé peut faire perdre des données."
        return (membership + details(item) + [consequence]).map { String(localized: $0) }.joined(separator: " ")
    }
}

extension AlertContent {
    static func stillRunning(_ process: RunningProcess) -> AlertContent {
        AlertContent(title: "\(process.name) est toujours ouvert", message: "Il n'a pas répondu à la demande d'arrêt. Vous pouvez forcer son arrêt.")
    }
}
