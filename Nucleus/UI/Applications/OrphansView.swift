import NucleusCore
import SwiftUI

struct OrphansView: View {
    @Environment(AppState.self) private var state
    @Environment(OrphansModel.self) private var model

    var body: some View {
        VStack(spacing: 0) {
            SectionHeader(explanation: "Aucune application installée ne revendique ces fichiers. Rien n'est coché d'avance : vérifiez avant de supprimer.") {
                Button("Relancer l'analyse", systemImage: "arrow.clockwise") { Task { await model.scan(state) } }
                    .disabled(model.cleanup.isScanning || state.isCleaning)
            }
            list
        }
    }

    private var list: some View {
        CleanupList(
            model: model.cleanup,
            emptyTitle: "Aucun dossier orphelin",
            confirmation: "Les éléments sélectionnés iront dans la Corbeille et pourront être restaurés depuis l'historique.",
            scan: { await model.scan(state) },
            clean: { await model.clean(state) }
        ) {
            ScoredSections(model: model.cleanup, showsIcons: true) { item in
                Text([item.locationName, item.doubt.map { String(localized: $0.explanation) }].compactMap { $0 }.joined(separator: " · "))
            }
        }
    }
}

private extension OrphanItem.Doubt {
    var explanation: LocalizedStringResource {
        switch self {
        case let .vendorInstalled(name): "Même éditeur que \(name), encore installée"
        case let .recentlyModified(date): "Modifié le \(date.formatted(date: .abbreviated, time: .omitted))"
        }
    }
}
