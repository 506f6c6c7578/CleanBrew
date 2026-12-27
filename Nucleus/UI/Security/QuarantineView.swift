import NucleusCore
import SwiftUI

struct QuarantineView: View {
    private struct Item: Identifiable, Sendable {
        let app: InstalledApp
        let record: QuarantineRecord

        var id: InstalledApp.ID { app.id }
    }

    @Environment(AppState.self) private var state
    @State private var items: [Item] = []
    @State private var isLoading = true

    var body: some View {
        Group {
            if items.isEmpty, !isLoading {
                EmptyStateView(title: "Aucune application en quarantaine", symbol: "checkmark.shield")
            } else {
                List {
                    ListExplanation(text: "macOS marque les apps téléchargées et les contrôle à leur première ouverture. Nucleus affiche cette marque sans jamais la retirer.")
                    ForEach(items, content: row)
                }
                .listStyle(.inset)
            }
        }
        .loading(isLoading ? Activity(title: "Lecture de la quarantaine...") : nil)
        .task(id: state.catalog.applications) { await load() }
    }

    private func row(for item: Item) -> some View {
        ItemRow(icon: .file(item.app.identity.bundleURL), title: item.app.identity.displayName) {
        } detail: {
            Text(origin(of: item.record))
        } trailing: {
            Badge(
                text: item.record.isApproved ? "Ouverture approuvée" : "Pas encore approuvée",
                color: item.record.isApproved ? .safe : .caution
            )
        }
        .contextMenu { FinderButton(url: item.app.identity.bundleURL) }
    }

    private func origin(of record: QuarantineRecord) -> String {
        let source = record.agent.map { String(localized: "Téléchargée par \($0)") } ?? String(localized: "Source inconnue")
        return [source, record.date?.formatted(date: .abbreviated, time: .shortened)].compactMap { $0 }.joined(separator: " · ")
    }

    private func load() async {
        await state.loadIfNeeded()
        items = await state.catalog.applications
            .concurrentCompactMap { app in QuarantineRecord(url: app.identity.bundleURL).map { Item(app: app, record: $0) } }
            .sorted { !$0.record.isApproved && $1.record.isApproved }
        isLoading = false
    }
}
