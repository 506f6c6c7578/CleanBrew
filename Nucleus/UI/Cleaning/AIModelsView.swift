import NucleusCore
import SwiftUI

struct AIModelsView: View {
    @Environment(AppState.self) private var state
    @Environment(AIModelsModel.self) private var model

    var body: some View {
        CleanupList(
            model: model.cleanup,
            explanation: "Modèles téléchargés par Hugging Face, LM Studio et Ollama, dans leurs dossiers habituels. Ceux d'Ollama partagent leurs fichiers : copiez la commande qui les supprime sans abîmer les autres.",
            emptyTitle: "Aucun modèle d'IA",
            emptyMessage: "Nucleus cherche les modèles de Hugging Face, LM Studio et Ollama.",
            confirmation: "Les modèles sélectionnés iront dans la Corbeille. Fermez d'abord les applications qui s'en servent. Un modèle que vous avez créé ou modifié ne pourra pas être téléchargé à nouveau.",
            scan: { await model.scan(state) },
            clean: { await model.clean(state) }
        ) {
            ForEach(model.cleanup.visibleItems) { item in
                HStack(spacing: 10) {
                    CleanupRow(item: item, model: model.cleanup, icon: .symbol("brain"), title: item.name) {
                        HStack(spacing: 6) {
                            Badge(verbatim: item.library.title, color: .brandSoft)
                            if let date = item.dateAdded { Text("ajouté le \(date.formatted(date: .abbreviated, time: .omitted))") }
                        }
                    }
                    if let command = item.removalCommand { CopyButton(title: "Copier la commande \(command)", text: command) }
                }
            }
        }
    }
}
