import NucleusCore
import SwiftUI

extension ScanModel where Value == Review {
    private static let freshness: TimeInterval = 15 * 60

    var isStale: Bool { value.map { Date.now.timeIntervalSince($0.date) > Self.freshness } ?? true }

    func scan(_ state: AppState) async {
        await scan(state) { progress in
            await state.loadIfNeeded()
            return await ReviewService(safety: state.safety, launchItems: state.launchItems)
                .review(catalog: state.catalog, inventory: state.inventory, progress: progress)
        }
        value.map(state.settings.remember)
    }
}

struct OverviewView: View {
    @Environment(AppState.self) private var state
    @Environment(SettingsStore.self) private var settings
    @Environment(ScanModel<Review>.self) private var model
    @State private var isShowingReport = false

    var body: some View {
        VStack(spacing: 0) {
            SectionHeader(explanation: explanation) {
                Button("Diagnostic...", systemImage: "doc.text.magnifyingglass") { isShowingReport = true }
                    .help("Prépare un résumé anonyme à joindre à une demande d'aide")
                    .disabled(model.value == nil)
                Button("Actualiser", systemImage: "arrow.clockwise") { Task { await model.scan(state) } }.disabled(model.isScanning)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    if let review = model.value {
                        let findings = state.findings
                        VStack(spacing: 12) {
                            ReviewStatus(findings: findings.new, ignoredCount: findings.known.count, unverified: review.unverified)
                            StorageSummary(capacity: review.capacity)
                            OverviewTiles(review: review)
                        }
                        if settings.isVisible(.activity) { RecentActivity() }
                        if !findings.new.isEmpty { ReviewFindings(findings: findings.new) }
                        if !findings.known.isEmpty { IgnoredFindings(findings: findings.known) }
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .loading(model.isScanning && !model.hasScanned ? Activity(title: "Votre Mac est passé en revue...", progress: model.progress) : nil)
        }
        .task { if model.isStale { await model.scan(state) } }
        .sheet(isPresented: $isShowingReport) {
            if let review = model.value { DiagnosticReportSheet(review: review) }
        }
    }

    private var explanation: LocalizedStringResource {
        guard let date = model.value?.date else { return "Nucleus lit l'état de votre Mac sans rien modifier." }
        return "Dernière lecture à \(date.formatted(date: .omitted, time: .shortened)). Nucleus lit l'état de votre Mac sans rien modifier."
    }
}

private struct ReviewStatus: View {
    @State private var machine: MachineInfo?
    let findings: [ReviewFinding]
    let ignoredCount: Int
    let unverified: [String]

    var body: some View {
        HStack(spacing: 14) {
            SymbolTile(symbol: findings.isEmpty ? "checkmark" : "list.bullet.clipboard", color: color, length: 48)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.title3.weight(.semibold))
                if findings.isEmpty, ignoredCount == 0 { Text("Aucun des points vérifiés ne demande votre attention.").foregroundStyle(.secondary) }
                Text(description).foregroundStyle(.secondary)
                IgnoredCount(count: ignoredCount)
                if !unverified.isEmpty {
                    Label("Non vérifié : \(unverified.formatted(.list(type: .and)))", systemImage: "questionmark.circle")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .card()
        .accessibilityElement(children: .combine)
        .task { machine = .current() }
    }

    private var title: LocalizedStringResource {
        guard findings.isEmpty else { return "\(findings.count) points à examiner" }
        return ignoredCount > 0 ? "Rien d'autre à signaler" : "Rien à signaler"
    }

    private var color: Color { findings.map(\.severity).min()?.color ?? .safe }

    private var description: String {
        guard let machine else { return " " }
        return ["macOS \(machine.systemVersion)", machine.processor, machine.memory.formatted(.byteCount(style: .memory))].joined(separator: " · ")
    }
}

private struct ReviewFindings: View {
    @Environment(AppState.self) private var state
    let findings: [ReviewFinding]

    var body: some View {
        CardSection(title: "À examiner", items: findings) { finding in
            HStack(spacing: 0) {
                Button { state.show(finding.subject.page) } label: {
                    CardRow(symbol: finding.subject.symbol, color: finding.severity.color, title: finding.title, detail: finding.detail) {
                        Badge(text: finding.severity.label, color: finding.severity.color)
                        RowChevron()
                    }
                }
                .buttonStyle(.plain)
                .accessibilityHint("Ouvre cette section")
                IgnoreButton(finding: finding).padding(.trailing, 14)
            }
        }
    }
}

private struct RecentActivity: View {
    private static let maximumRecords = 3

    @Environment(AppState.self) private var state
    @State private var records: [LogRecord] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if records.isEmpty {
                Text("Activité récente").font(.headline)
                Text("Les suppressions, les commandes et les modifications faites avec Nucleus apparaîtront ici.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else {
                CardSection(title: "Activité récente", items: records, showAll: { state.show(ActivityTab.log) }) { row(for: $0) }
            }
        }
        .task(id: state.isBusy) { records = Array(await state.log.records().prefix(Self.maximumRecords)) }
    }

    private func row(for record: LogRecord) -> some View {
        CardRow(
            symbol: record.status.symbol, color: record.status.color, title: String(localized: record.category.title),
            detail: record.subject, detailLimit: 1
        ) {
            if record.isSimulation { Badge(text: "Simulation", color: .brandSoft) }
            if record.status != .succeeded { Badge(text: record.status.label, color: record.status.color) }
            Text(record.date.formatted(.relative(presentation: .named))).font(.callout).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct StorageSummary: View {
    @Environment(CachesModel.self) private var caches
    @Environment(DeveloperCachesModel.self) private var developerCaches
    let capacity: VolumeCapacity?

    var body: some View {
        let space = ReclaimableSpace(caches: caches, developerCaches: developerCaches)
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                SymbolTile(symbol: "internaldrive", length: 40)
                Text(capacity?.availableLabel ?? "—").font(.title3.weight(.semibold)).lineLimit(1)
                Spacer(minLength: 8)
                ReclaimButton(space: space)
            }
            if let capacity { SegmentBar(parts: capacity.parts(reclaimable: space.size ?? 0)) }
        }
        .padding(16)
        .card()
    }
}

extension VolumeCapacity {
    var used: Int64 { max(0, total - available) }
    var availableLabel: String { String(localized: "\(available.formatted(.byteCount(style: .file))) disponibles sur le disque") }

    func parts(reclaimable: Int64) -> [SegmentBar.Part] {
        let caches = min(reclaimable, used)
        return [
            SegmentBar.Part(title: "Utilisé", size: used - caches, color: .brand),
            SegmentBar.Part(title: "Caches libérables", size: caches, color: .caution),
            availablePart,
        ]
    }

    var availablePart: SegmentBar.Part { SegmentBar.Part(title: "Disponible", size: available, color: .secondary.opacity(0.25)) }
}

private struct OverviewTiles: View {
    @Environment(AppState.self) private var state
    @Environment(SettingsStore.self) private var settings
    let review: Review

    var body: some View {
        TileGrid(columnCount: 3) {
            if settings.isVisible(.protection) {
                ForEach(review.protections.filter { [.diskEncryption, .systemUpdates].contains($0.kind) }) { check in
                    TileButton { state.section = .protection } tile: {
                        StatTile(
                            title: check.kind.title, value: String(localized: check.summary), detail: check.detail,
                            symbol: check.kind.symbol, color: check.level.color
                        )
                    }
                    .help(check.detail)
                }
                tile(.protection, value: "\(activeProtections) / \(review.protections.count)", detail: "protections actives", color: protectionColor)
            }
            if settings.isVisible(.processes) { TileButton { state.section = .processes } tile: { SystemLoadTile() } }
            if settings.isVisible(.packages), state.isBrewInstalled {
                let outdated = state.inventory.outdated.count
                tile(
                    .packages, value: outdated.formatted(), detail: packageDetail,
                    color: outdated > 0 ? .caution : state.isPackageListStale ? .brandSoft : .safe
                )
            }
            if settings.isVisible(.battery), let battery = review.battery {
                tile(.battery, value: battery.healthLabel, detail: "de sa capacité d'origine")
            }
        }
    }

    private var packageDetail: LocalizedStringResource {
        guard state.isPackageListStale else { return "mises à jour Homebrew" }
        guard let date = state.lastHomebrewUpdate else { return "mises à jour connues, à vérifier" }
        return "mises à jour, liste du \(date.formatted(.dateTime.day().month(.abbreviated)))"
    }

    private var activeProtections: Int { review.protections.count { $0.level == .safe } }
    private var protectionColor: Color { review.protections.contains { $0.needsAttention && !settings.ignoredFindings.covers($0) } ? .caution : .safe }

    private func tile(_ section: AppSection, value: String, detail: LocalizedStringResource, color: Color = .brandSoft) -> some View {
        TileButton { state.section = section } tile: {
            StatTile(title: section.title, value: value, detail: String(localized: detail), symbol: section.symbol, color: color)
        }
    }
}

private extension ProtectionCheck {
    var summary: LocalizedStringResource {
        switch (kind, level) {
        case (_, .unknown): "Inconnu"
        case (.diskEncryption, .safe): "Activé"
        case (.diskEncryption, .information): "En cours"
        case (.diskEncryption, _): "Désactivé"
        case (.systemUpdates, .safe): "À jour"
        default: level.label
        }
    }
}

extension ReviewFinding.Severity {
    var color: Color {
        switch self {
        case .critical: .critical
        case .attention: .caution
        case .information: .brandSoft
        }
    }
}

extension ReviewFinding.Subject {
    var page: AppPage {
        switch self {
        case .protection: .section(.protection)
        case .diskSpace: .storage(.summary)
        case .battery: .section(.battery)
        case .brokenLaunchItems, .untrustedLaunchItems: .section(.launchItems)
        case .untrustedApplications: .section(.integrity)
        case .intelSoftware: .section(.compatibility)
        case .crashes: .section(.crashes)
        case .certificates: .keys(.certificates)
        case .sshKeys: .keys(.ssh)
        case .packages: .section(.packages)
        }
    }

    var symbol: String {
        if case let .protection(kind) = self { return kind.symbol }
        return page.section.symbol
    }
}
