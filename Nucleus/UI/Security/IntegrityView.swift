import NucleusCore
import SwiftUI

struct IntegrityView: View {
    private struct Report: Identifiable, Sendable {
        let app: InstalledApp
        let signature: AppSignature

        var id: InstalledApp.ID { app.id }
    }

    private enum Filter: Int {
        case all
        case watched
        case notarized
        case store

        func matches(_ report: Report) -> Bool {
            switch self {
            case .all: true
            case .watched: report.signature.trust < .notarized
            case .notarized: report.signature.trust == .notarized
            case .store: report.signature.trust > .notarized
            }
        }
    }

    private enum Verification: Equatable {
        case running
        case intact
        case altered(String)
    }

    @Environment(AppState.self) private var state
    @State private var reports: [Report] = []
    @State private var verifications: [InstalledApp.ID: Verification] = [:]
    @State private var filter = Filter.all.rawValue
    @State private var search = ""
    @State private var progress = WorkProgress()
    @State private var isLoading = true
    @State private var selected: Report?

    var body: some View {
        VStack(spacing: 0) {
            SectionHeader(explanation: "La signature prouve qui a publié l'app. « Vérifier » relit aussi tous ses fichiers pour détecter une modification.") {}
            VStack(spacing: 0) {
                FilterTiles(tiles: tiles, selection: $filter)
                content
            }
            .loading(isLoading ? Activity(title: "Lecture des signatures...", progress: progress) : nil)
        }
        .searchable(text: $search, prompt: "Nom, éditeur ou identifiant")
        .task(id: state.catalog.applications) { await load() }
        .sheet(item: $selected) { report in
            TrustView(app: report.app) { verification(of: report.app) }
        }
    }

    @ViewBuilder
    private var content: some View {
        if rows.isEmpty, !search.isEmpty {
            EmptySearchView(search: $search)
        } else if rows.isEmpty, !isLoading {
            EmptyStateView(title: "Aucune application dans cette liste", symbol: "checkmark.circle")
        } else {
            List(rows, rowContent: row).listStyle(.inset)
        }
    }

    private var tiles: [FilterTile] {
        func count(_ filter: Filter) -> Int { reports.count(where: filter.matches) }
        return [
            FilterTile(id: Filter.all.rawValue, title: "Toutes", count: reports.count, symbol: "square.grid.2x2"),
            FilterTile(id: Filter.watched.rawValue, title: "À surveiller", count: count(.watched), symbol: "exclamationmark.triangle", color: count(.watched) > 0 ? .caution : .safe),
            FilterTile(id: Filter.notarized.rawValue, title: "Notariées", count: count(.notarized), symbol: "checkmark.seal", color: .safe),
            FilterTile(id: Filter.store.rawValue, title: "App Store et Apple", count: count(.store), symbol: "bag", color: .safe),
        ]
    }

    private var rows: [Report] {
        let filter = Filter(rawValue: filter) ?? .all
        return reports.filter { report in
            filter.matches(report) && (search.isEmpty || [report.app.identity.displayName, report.app.identity.bundleIdentifier, report.signature.authority ?? ""]
                .contains { $0.localizedCaseInsensitiveContains(search) })
        }
    }

    private func row(for report: Report) -> some View {
        ItemRow(icon: .file(report.app.identity.bundleURL), title: report.app.identity.displayName) {
            Badge(text: report.signature.trust.label, color: report.signature.trust.color)
                .help(Text(report.signature.trust.explanation))
            if !report.signature.hasHardenedRuntime, report.signature.trust > .unsigned {
                Badge(text: "Sans protection renforcée", color: .secondary)
                    .help("Cette app n'active pas le « hardened runtime », qui limite l'injection de code")
            }
        } detail: {
            Text(report.signature.authority ?? String(localized: report.signature.trust.explanation))
                .font(.technical)
                .textSelection(.enabled)
        } trailing: {
            verification(of: report.app)
            Button("Détails...") { selected = report }
                .accessibilityLabel("Détails : \(report.app.identity.displayName)")
        }
        .contextMenu { FinderButton(url: report.app.identity.bundleURL) }
    }

    @ViewBuilder
    private func verification(of app: InstalledApp) -> some View {
        switch verifications[app.id] {
        case .running:
            ProgressView().controlSize(.small)
        case .intact:
            Label("Intacte", systemImage: "checkmark.circle.fill").foregroundStyle(.safe)
        case let .altered(reason):
            Label("Modifiée", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.critical).help(reason)
        case nil:
            Button("Vérifier") { Task { await verify(app) } }
                .accessibilityLabel("Vérifier", of: app.identity.displayName)
        }
    }

    private func load() async {
        await state.loadIfNeeded()
        reports = await state.catalog.applications
            .concurrentCompactMap(progress: progress) { Report(app: $0, signature: SignatureInspector.signature(of: $0.identity.bundleURL)) }
            .sorted { ($0.signature.trust, $0.app.identity.displayName) < ($1.signature.trust, $1.app.identity.displayName) }
        isLoading = false
    }

    private func verify(_ app: InstalledApp) async {
        verifications[app.id] = .running
        let problem = await Self.integrityProblem(of: app.identity.bundleURL)
        verifications[app.id] = problem.map(Verification.altered) ?? .intact
    }

    private nonisolated static func integrityProblem(of url: URL) async -> String? {
        SignatureInspector.integrityProblem(of: url)
    }
}
