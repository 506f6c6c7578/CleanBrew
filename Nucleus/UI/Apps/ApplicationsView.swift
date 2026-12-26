import NucleusCore
import SwiftUI

struct ApplicationsView: View {
    @Environment(AppState.self) private var state
    @State private var search = ""
    @State private var sortOrder = [KeyPathComparator(\InstalledApp.sortName)]
    @State private var selection: InstalledApp.ID?

    var body: some View {
        VStack(spacing: 0) {
            ForEach(state.removedApplications) { app in
                RemovedApplicationNotice(app: app).appears(from: .top)
            }
            content
        }
        .animates(state.removedApplications.map(\.id))
        .loading(state.isLoading ? Activity(title: "Analyse des applications...") : nil)
        .searchable(text: $search, prompt: "Nom ou identifiant")
        .inspector(isPresented: Binding { state.target != nil } set: { if !$0 { close() } }) {
            if let target = state.target {
                ResidualsView(model: target, onClose: close)
                    .id(ObjectIdentifier(target))
                    .inspectorColumnWidth(min: 380, ideal: 430, max: 640)
            }
        }
        .onChange(of: selection) { _, id in
            guard id != state.target?.app.id, let app = state.applications.first(where: { $0.id == id }) else { return }
            state.review(app, isRemoved: false)
        }
        .onChange(of: state.target?.app.id) { _, id in
            if id != selection { selection = state.applications.contains { $0.id == id } ? id : nil }
        }
        .onAppear { selection = state.target?.app.id }
    }

    @ViewBuilder
    private var content: some View {
        if rows.isEmpty, !search.isEmpty {
            EmptySearchView(search: $search)
        } else if rows.isEmpty, !state.isLoading {
            EmptyStateView(title: "Aucune application", symbol: "square.grid.2x2")
        } else {
            table
        }
    }

    private var table: some View {
        Table(rows, selection: $selection, sortOrder: $sortOrder) {
            TableColumn("Application", value: \.sortName) { app in
                HStack(spacing: 10) {
                    AppIcon(url: app.identity.bundleURL, length: 28)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(app.identity.displayName)
                        Text(app.version.map { "Version \($0)" } ?? app.identity.bundleIdentifier)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .lineLimit(1)
                }
                .padding(.vertical, 2)
            }
            .width(min: 180, ideal: 300)
            TableColumn("Source", value: \.source.label) { app in
                Badge(verbatim: app.source.label, color: app.source.color)
            }
            .width(min: 76, ideal: 90)
            TableColumn("Taille", value: \.sortSize) { app in
                SizeText(size: app.size)
            }
            .width(min: 70, ideal: 80)
            TableColumn("Ouverte le", value: \.sortDate) { app in
                Text(app.lastUsed?.formatted(date: .abbreviated, time: .omitted) ?? String(localized: "Jamais"))
                    .foregroundStyle(.secondary)
            }
            .width(min: 96, ideal: 130)
        }
        .alternatingRowBackgrounds(.disabled)
    }

    private var rows: [InstalledApp] {
        let matches = search.isEmpty ? state.applications : state.applications.filter {
            $0.identity.displayName.localizedCaseInsensitiveContains(search)
                || $0.identity.bundleIdentifier.localizedCaseInsensitiveContains(search)
        }
        return matches.sorted(using: sortOrder)
    }

    private func close() {
        state.target = nil
        selection = nil
    }
}

private extension InstalledApp {
    var sortName: String { identity.displayName.lowercased() }
    var sortSize: Int64 { size ?? 0 }
    var sortDate: Date { lastUsed ?? .distantPast }
}

private struct RemovedApplicationNotice: View {
    @Environment(AppState.self) private var state
    let app: InstalledApp

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "trash").foregroundStyle(.caution)
                Text("\(app.identity.displayName) a été supprimée, des fichiers peuvent rester.").lineLimit(1)
                Spacer(minLength: 8)
                Button("Ignorer") { state.dismissRemoval(of: app) }
                Button("Examiner") { state.review(app, isRemoved: true) }.prominent()
            }
            .controlSize(.small)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            Divider()
        }
    }
}
