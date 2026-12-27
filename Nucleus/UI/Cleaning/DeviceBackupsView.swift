import NucleusCore
import SwiftUI

extension ScanModel where Value == [DeviceBackup] {
    func scan(_ state: AppState) async {
        await scan(state) { try await DeviceBackupInventory().backups(progress: $0) }
    }
}

struct DeviceBackupsView: View {
    @Environment(AppState.self) private var state
    @Environment(ScanModel<[DeviceBackup]>.self) private var model

    var body: some View {
        content
            .loading(model.isScanning || !model.hasScanned ? Activity(title: "Mesure des sauvegardes...", progress: model.progress ?? WorkProgress()) : nil)
            .task(id: state.hasFullDiskAccess) { if model.problem != nil || !model.hasScanned { await model.scan(state) } }
    }

    @ViewBuilder
    private var content: some View {
        if let problem = model.problem {
            AccessProblemView(title: "Sauvegardes illisibles", message: problem.localizedDescription)
        } else if let backups = model.value, backups.isEmpty {
            EmptyStateView(title: "Aucune sauvegarde d'iPhone ou d'iPad", symbol: "iphone", message: "Le Finder n'a enregistré aucune sauvegarde sur ce Mac.")
        } else {
            List {
                ListExplanation(text: "Sauvegardes locales créées par le Finder. Elles ne peuvent pas être recréées : Nucleus les montre sans les supprimer. Pour en retirer une, branchez l'appareil, ouvrez-le dans le Finder et choisissez Gérer les sauvegardes.")
                ForEach(model.value ?? [], content: row)
            }
            .listStyle(.inset)
        }
    }

    private func row(for backup: DeviceBackup) -> some View {
        ItemRow(icon: .symbol(backup.productName?.hasPrefix("iPad") == true ? "ipad" : "iphone"), title: backup.deviceName ?? String(localized: "Appareil inconnu")) {
            Badge(text: backup.isEncrypted ? "Chiffrée" : "Non chiffrée", color: backup.isEncrypted ? .safe : .caution)
        } detail: {
            Text(detail(of: backup))
        } trailing: {
            SizeText(size: backup.size).font(.callout)
        }
        .contextMenu { FinderButton(url: backup.url) }
    }

    private func detail(of backup: DeviceBackup) -> String {
        [
            backup.productName,
            backup.systemVersion.map { String(localized: "Version \($0)") },
            backup.date.map { String(localized: "sauvegardé le \($0.formatted(date: .abbreviated, time: .shortened))") },
        ].compactMap { $0 }.joined(separator: " · ")
    }
}
