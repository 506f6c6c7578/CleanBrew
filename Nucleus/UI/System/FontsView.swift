import NucleusCore
import SwiftUI

struct FontsView: View {
    private static let sample: LocalizedStringResource = "Portez ce vieux whisky au juge blond"

    @Environment(AppState.self) private var state
    @Environment(FontsModel.self) private var model

    var body: some View {
        CleanupList(
            model: model.cleanup,
            explanation: "Polices ajoutées pour vous ou pour tous les utilisateurs. Celles de macOS ne sont jamais proposées. Nucleus ne peut pas savoir si un document en utilise une.",
            emptyTitle: "Aucune police",
            emptyMessage: "Vous n'avez ajouté aucune police.",
            confirmation: "Les polices sélectionnées iront dans la Corbeille. Les documents qui les utilisent changeront d'apparence. Pour une police installée par Homebrew, passez plutôt par Paquets et casks.",
            scan: { await model.scan(state) },
            clean: { await model.clean(state) }
        ) {
            ForEach(model.cleanup.visibleItems) { item in
                CleanupRow(item: item, model: model.cleanup, icon: .symbol("textformat"), title: title(of: item)) {
                    Text(Self.sample).font(.custom(item.postScriptNames[0], size: 15)).foregroundStyle(.primary)
                    HStack(spacing: 6) {
                        if !item.duplicates.isEmpty {
                            Badge(text: "Doublon", color: .caution)
                                .help("Aussi présente dans :\n\(item.duplicates.map(\.path).joined(separator: "\n"))")
                        }
                        if let version = item.version { Text("version \(version)") }
                        Text(item.file.url.abbreviatedPath)
                            .font(.technical)
                            .truncationMode(.middle)
                    }
                }
            }
        }
    }

    private func title(of item: FontItem) -> String {
        item.styleNames.count == 1 ? "\(item.familyName) \(item.styleNames[0])" : String(localized: "\(item.familyName), \(item.styleNames.count) styles")
    }
}
