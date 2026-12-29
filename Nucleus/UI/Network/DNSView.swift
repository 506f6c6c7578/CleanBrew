import NucleusCore
import Observation
import SwiftUI

@MainActor
@Observable
final class DNSModel {
    var domain = ""
    private(set) var servers: [String] = []
    private(set) var report: DNSReport?
    private(set) var isTesting = false

    func loadServers() async {
        servers = await Self.configuredServers()
    }

    func test(_ state: AppState) async {
        guard !isTesting else { return }
        isTesting = true
        defer { isTesting = false }
        await loadServers()
        do {
            report = try await DNSDiagnostic().report(for: domain)
        } catch {
            state.report(error, title: "Test impossible")
        }
    }

    private nonisolated static func configuredServers() async -> [String] { DNSDiagnostic.configuredServers() }
}

struct DNSView: View {
    private struct Row: Identifiable {
        let id: String
        let title: String
        let symbol: String
        let reply: DNSReply?
    }

    @Environment(AppState.self) private var state
    @Environment(DNSModel.self) private var model

    var body: some View {
        @Bindable var model = model

        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Compare la réponse que reçoit votre Mac à celle de chacun de vos serveurs DNS. Le domaine leur est envoyé seulement quand vous cliquez sur Tester.")
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 10) {
                        TextField("Domaine à tester", text: $model.domain, prompt: Text(verbatim: "example.com"))
                            .textFieldStyle(.roundedBorder)
                            .font(.body.monospaced())
                            .frame(maxWidth: 360)
                            .onSubmit(test)
                        Button("Tester", action: test).prominent().disabled(!canTest)
                        if model.isTesting { ProgressView().controlSize(.small).accessibilityLabel("Test en cours...") }
                    }
                }
                CardSection(title: "Ce que voit votre Mac", items: [systemRow], row: card)
                if model.servers.isEmpty {
                    Text("macOS n'indique aucun serveur DNS. Votre Mac est peut-être hors ligne.").foregroundStyle(.secondary)
                } else {
                    CardSection(title: "Vos serveurs DNS", items: serverRows, row: card)
                }
                if model.report != nil {
                    Text("Des adresses différentes sont fréquentes : beaucoup de sites répondent selon l'endroit. La réponse du Mac peut venir de sa mémoire, et un VPN ou un profil DNS chiffré peut passer par un autre serveur.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .task { await model.loadServers() }
    }

    private var canTest: Bool { !model.isTesting && (try? DNSDiagnostic.domain(from: model.domain)) != nil }

    private var systemRow: Row {
        Row(id: "system", title: model.report?.domain ?? String(localized: "Réponse de macOS"), symbol: "laptopcomputer", reply: model.report?.system)
    }

    private var serverRows: [Row] {
        let replies = Dictionary((model.report?.servers ?? []).map { ($0.server, $0.reply) }) { first, _ in first }
        return model.servers.map { Row(id: $0, title: $0, symbol: "server.rack", reply: replies[$0]) }
    }

    private func card(for row: Row) -> some View {
        CardRow(symbol: row.symbol, color: row.reply?.status.color ?? .brandSoft, title: row.title, detail: detail(of: row.reply)) {
            if let reply = row.reply {
                if let duration = reply.durationLabel { Text(duration).font(.callout).monospacedDigit().foregroundStyle(.secondary) }
                Badge(text: reply.status.label, color: reply.status.color)
            }
        }
        .textSelection(.enabled)
        .accessibilityElement(children: .combine)
    }

    private func detail(of reply: DNSReply?) -> String {
        guard let reply else { return String(localized: "Pas encore testé") }
        return reply.addresses.isEmpty ? String(localized: "Aucune adresse reçue") : reply.addresses.joined(separator: ", ")
    }

    private func test() {
        guard canTest else { return }
        Task { await model.test(state) }
    }
}

private extension DNSReply.Status {
    var color: Color {
        switch self {
        case .resolved: .safe
        case .noAddress, .unknownDomain: .caution
        case .refused, .failed, .unanswered: .critical
        }
    }
}
