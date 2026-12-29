import NucleusCore
import SwiftUI

extension ScanModel where Value == [ProtectionCheck] {
    func scan(_ state: AppState) async {
        await scan(state) { await ProtectionService().checks(progress: $0) }
    }
}

struct ProtectionView: View {
    @Environment(AppState.self) private var state
    @Environment(\.openURL) private var openURL
    @Environment(ScanModel<[ProtectionCheck]>.self) private var model

    var body: some View {
        VStack(spacing: 0) {
            SectionHeader(explanation: "Protections de macOS, lues sans rien modifier. Chaque bouton ouvre le réglage concerné.") {
                Button("Actualiser", systemImage: "arrow.clockwise") { Task { await model.scan(state) } }.disabled(model.isScanning)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    if let checks = model.value {
                        ProtectionSummary(checks: checks)
                        group("À vérifier", checks.filter { $0.level <= .unknown }.sorted { $0.level < $1.level })
                        group("Pour information", checks.filter { $0.level == .information })
                        group("Actives", checks.filter { $0.level == .safe })
                        RelatedAudits()
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .loading(model.isScanning && !model.hasScanned ? Activity(title: "Vérification des protections...") : nil)
        }
        .task { await model.scan(state) }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task { await model.scan(state) }
        }
    }

    @ViewBuilder
    private func group(_ title: LocalizedStringResource, _ checks: [ProtectionCheck]) -> some View {
        if !checks.isEmpty {
            CardSection(title: title, items: checks) { check in
                CardRow(symbol: check.kind.symbol, color: check.level.color, title: String(localized: check.kind.title), detail: check.detail) {
                    if check.level == .safe {
                        Label { Text(check.level.label) } icon: { Image(systemName: "checkmark.circle.fill") }
                            .font(.callout)
                            .foregroundStyle(check.level.color)
                    } else {
                        Badge(text: check.level.label, color: check.level.color)
                    }
                    if let url = check.kind.settingsURL { Button("Ouvrir le réglage...") { openURL(url) }.controlSize(.small) }
                    if let url = check.kind.documentationURL {
                        Button("Explication d'Apple", systemImage: "questionmark.circle") { openURL(url) }
                            .labelStyle(.iconOnly)
                            .buttonStyle(.borderless)
                            .help("Ouvre l'explication d'Apple dans votre navigateur")
                    }
                }
            }
        }
    }
}

private struct RelatedAudits: View {
    private struct Audit: Identifiable {
        let page: AppPage
        let detail: LocalizedStringResource

        var id: AppPage { page }
    }

    private static let audits = [
        Audit(page: .section(.privacy), detail: "Applications qui ont accès au disque, à l'écran ou au clavier"),
        Audit(page: .section(.integrity), detail: "Éditeur, signature et origine de chaque application"),
        Audit(page: .section(.launchItems), detail: "Programmes qui se lancent en arrière-plan"),
    ]

    @Environment(AppState.self) private var state

    var body: some View {
        let audits = Self.audits.filter { state.settings.isVisible($0.page.section) }
        if !audits.isEmpty {
            CardSection(title: "À contrôler aussi", items: audits) { audit in
                CardRow(symbol: audit.page.section.symbol, color: .brandSoft, title: String(localized: audit.page.title), detail: String(localized: audit.detail)) {
                    Button("Examiner") { state.show(audit.page) }
                        .controlSize(.small)
                        .accessibilityLabel("Examiner : \(String(localized: audit.page.title))")
                }
            }
        }
    }
}

private struct ProtectionSummary: View {
    let checks: [ProtectionCheck]

    var body: some View {
        HStack(spacing: 14) {
            SymbolTile(symbol: count == 0 ? "checkmark.shield.fill" : "exclamationmark.shield.fill", color: color, length: 48)
            VStack(alignment: .leading, spacing: 2) {
                Text(count == 0 ? "Les protections essentielles sont actives" : "\(count) protections à vérifier").font(.title3.weight(.semibold))
                Text("Protections actives : \(checks.count { $0.level == .safe }) sur \(checks.count)").foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .card()
        .accessibilityElement(children: .combine)
    }

    private var count: Int { checks.count(where: \.needsAttention) }
    private var color: Color { checks.map(\.level).min().flatMap { $0 <= .attention ? $0.color : nil } ?? .safe }
}

extension ProtectionCheck.Level {
    var color: Color {
        switch self {
        case .critical: .critical
        case .attention: .caution
        case .unknown, .information: .secondary
        case .safe: .safe
        }
    }
}

extension ProtectionCheck.Kind {
    var symbol: String {
        switch self {
        case .diskEncryption: "internaldrive"
        case .systemIntegrity: "gearshape.2"
        case .applicationControl: "app.badge.checkmark"
        case .malwareProtection: "ladybug"
        case .firewall: "flame"
        case .screenLock: "lock.display"
        case .automaticLogin: "person.badge.key"
        case .systemUpdates: "arrow.down.circle"
        case .securityFixes: "cross.case"
        case .remoteAccess: "rectangle.connected.to.line.below"
        case .backup: "externaldrive.badge.timemachine"
        }
    }
}
