import NucleusCore
import SwiftUI

struct IntegrityView: View {
    private struct Report: Identifiable, Sendable {
        let app: InstalledApp
        let signature: AppSignature

        var id: InstalledApp.ID { app.id }
    }

    private enum Verification: Equatable {
        case running
        case intact
        case altered(String)
    }

    @Environment(AppState.self) private var state
    @State private var reports: [Report] = []
    @State private var verifications: [InstalledApp.ID: Verification] = [:]
    @State private var search = ""
    @State private var isLoading = true

    var body: some View {
        VStack(spacing: 0) {
            SectionHeader(explanation: "La signature prouve qui a publié l'app. « Vérifier » relit aussi tous ses fichiers pour détecter une modification.") {
                Text(summary).font(.callout).foregroundStyle(.secondary)
            }
            content.loading(isLoading ? Activity(title: "Lecture des signatures...") : nil)
        }
        .searchable(text: $search, prompt: "Nom, éditeur ou identifiant")
        .task(id: state.catalog.applications) { await load() }
    }

    @ViewBuilder
    private var content: some View {
        if rows.isEmpty, !search.isEmpty {
            EmptySearchView(search: $search)
        } else {
            List(rows, rowContent: row).listStyle(.inset)
        }
    }

    private var rows: [Report] {
        guard !search.isEmpty else { return reports }
        return reports.filter { report in
            [report.app.identity.displayName, report.app.identity.bundleIdentifier, report.signature.authority ?? ""]
                .contains { $0.localizedCaseInsensitiveContains(search) }
        }
    }

    private var summary: String {
        let count = reports.count { $0.signature.trust < .notarized }
        return count == 0 ? "Aucune app à surveiller" : "\(count.counted("app")) à surveiller"
    }

    private func row(for report: Report) -> some View {
        HStack(spacing: 10) {
            AppIcon(url: report.app.identity.bundleURL, length: 28)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(report.app.identity.displayName).fontWeight(.medium)
                    Badge(text: report.signature.trust.label, color: report.signature.trust.color)
                    if !report.signature.hasHardenedRuntime, report.signature.trust > .unsigned {
                        Badge(text: "Sans protection renforcée", color: .secondary)
                            .help("Cette app n'active pas le « hardened runtime », qui limite l'injection de code")
                    }
                }
                Text(report.signature.authority ?? report.signature.trust.explanation)
                    .font(.technical)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
            .lineLimit(1)
            .help(report.signature.trust.explanation)
            Spacer(minLength: 8)
            verification(of: report.app)
        }
        .padding(.vertical, 3)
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
        }
    }

    private func load() async {
        await state.loadIfNeeded()
        reports = await state.catalog.applications
            .concurrentCompactMap { Report(app: $0, signature: SignatureInspector.signature(of: $0.identity.bundleURL)) }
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

private extension AppSignature.Trust {
    var label: String {
        switch self {
        case .invalid: "Signature invalide"
        case .unsigned: "Non signée"
        case .unidentified: "Développeur non identifié"
        case .developerID: "Notarisation non confirmée"
        case .notarized: "Notariée"
        case .appStore: "App Store"
        case .apple: "Apple"
        }
    }

    var explanation: String {
        switch self {
        case .invalid: "L'app ne correspond plus à sa signature. Réinstallez-la depuis sa source officielle."
        case .unsigned: "Rien ne permet de savoir qui a publié cette app."
        case .unidentified: "Signée sans certificat de développeur reconnu par Apple."
        case .developerID: "Développeur identifié par Apple, mais aucune preuve de notarisation n'est présente sur ce Mac."
        case .notarized: "Développeur identifié et app analysée par Apple."
        case .appStore: "Vérifiée et distribuée par l'App Store."
        case .apple: "Publiée par Apple."
        }
    }

    var color: Color {
        switch self {
        case .invalid, .unsigned: .critical
        case .unidentified, .developerID: .caution
        case .notarized, .appStore, .apple: .safe
        }
    }
}
