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
    }
}

struct OverviewView: View {
    @Environment(AppState.self) private var state
    @Environment(SettingsStore.self) private var settings
    @Environment(ScanModel<Review>.self) private var model

    var body: some View {
        VStack(spacing: 0) {
            SectionHeader(explanation: explanation) {
                Button("Actualiser", systemImage: "arrow.clockwise") { Task { await model.scan(state) } }.disabled(model.isScanning)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    StorageSummary(capacity: model.value?.capacity)
                    if let review = model.value {
                        OverviewTiles(review: review)
                        findings(review.findings.filter { settings.isVisible($0.subject.page.section) })
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .loading(model.isScanning && !model.hasScanned ? Activity(title: "Votre Mac est passé en revue...", progress: model.progress) : nil)
        }
        .task { if model.isStale { await model.scan(state) } }
    }

    private var explanation: LocalizedStringResource {
        guard let date = model.value?.date else { return "Nucleus lit l'état de votre Mac sans rien modifier." }
        return "Dernière lecture à \(date.formatted(date: .omitted, time: .shortened)). Nucleus lit l'état de votre Mac sans rien modifier."
    }

    @ViewBuilder
    private func findings(_ findings: [ReviewFinding]) -> some View {
        if findings.isEmpty {
            HStack(spacing: 14) {
                SymbolTile(symbol: "checkmark", color: .safe, length: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Rien à signaler").font(.headline)
                    Text("Aucun des points vérifiés ne demande votre attention.").foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .card()
        } else {
            CardSection(title: "À examiner", items: findings) { finding in
                Button { state.show(finding.subject.page) } label: {
                    CardRow(symbol: finding.subject.symbol, color: finding.severity.color, title: finding.title, detail: finding.detail) {
                        Badge(text: finding.severity.label, color: finding.severity.color)
                        Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary).accessibilityHidden(true)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityHint("Ouvre cette section")
            }
        }
    }
}

private struct StorageSummary: View {
    @Environment(AppState.self) private var state
    @Environment(CachesModel.self) private var caches
    @Environment(DeveloperCachesModel.self) private var developerCaches
    @State private var machine: MachineInfo?
    let capacity: VolumeCapacity?

    var body: some View {
        let space = ReclaimableSpace(caches: caches, developerCaches: developerCaches)
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                SymbolTile(symbol: "internaldrive", length: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text(availability).font(.title3.weight(.semibold))
                    Text(description).foregroundStyle(.secondary)
                }
                .lineLimit(1)
                Spacer(minLength: 8)
                ReclaimButton(space: space)
            }
            if let capacity {
                CapacityBar(capacity: capacity, reclaimable: space.size ?? 0)
            }
        }
        .padding(16)
        .card()
        .task { machine = .current() }
    }

    private var availability: String {
        capacity.map { String(localized: "\($0.available.formatted(.byteCount(style: .file))) disponibles sur le disque") } ?? "—"
    }

    private var description: String {
        guard let machine else { return " " }
        return ["macOS \(machine.systemVersion)", machine.processor, machine.memory.formatted(.byteCount(style: .memory))].joined(separator: " · ")
    }
}

private struct CapacityBar: View {
    private struct Part: Identifiable {
        let id: Int
        let title: LocalizedStringResource
        let size: Int64
        let color: Color
    }

    private static let gap: CGFloat = 2

    let capacity: VolumeCapacity
    let reclaimable: Int64

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            GeometryReader { geometry in
                HStack(spacing: Self.gap) {
                    ForEach(parts) { part in
                        Rectangle().fill(part.color).frame(width: width(of: part, in: geometry.size.width))
                    }
                }
            }
            .frame(height: 10)
            .clipShape(.capsule)
            .accessibilityHidden(true)
            HStack(spacing: 16) {
                ForEach(parts) { part in
                    HStack(spacing: 6) {
                        Circle().fill(part.color).frame(width: 8, height: 8).accessibilityHidden(true)
                        Text(part.title)
                        Text(part.size.formatted(.byteCount(style: .file))).foregroundStyle(.secondary).monospacedDigit()
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .font(.caption)
        }
        .animates(reclaimable)
    }

    private var parts: [Part] {
        let used = max(0, capacity.total - capacity.available)
        let caches = min(reclaimable, used)
        return [
            Part(id: 0, title: "Utilisé", size: used - caches, color: .brand),
            Part(id: 1, title: "Caches libérables", size: caches, color: .caution),
            Part(id: 2, title: "Disponible", size: capacity.available, color: .secondary.opacity(0.25)),
        ].filter { $0.size > 0 }
    }

    private func width(of part: Part, in length: CGFloat) -> CGFloat {
        let available = length - Self.gap * CGFloat(parts.count - 1)
        return max(3, available * CGFloat(part.size) / CGFloat(max(1, capacity.total)))
    }
}

private struct OverviewTiles: View {
    @Environment(AppState.self) private var state
    @Environment(SettingsStore.self) private var settings
    let review: Review

    var body: some View {
        TileGrid(minimumWidth: 200) {
            if settings.isVisible(.protection) {
                tile(.protection, value: "\(activeProtections) / \(review.protections.count)", detail: "protections actives", color: protectionColor)
            }
            if settings.isVisible(.uninstaller) {
                tile(.uninstaller, value: state.applications.count.formatted(), detail: "applications installées")
            }
            if settings.isVisible(.packages), state.isBrewInstalled {
                let outdated = state.inventory.outdated.count
                tile(.packages, value: outdated.formatted(), detail: "mises à jour Homebrew", color: outdated > 0 ? .caution : .safe)
            }
            if settings.isVisible(.battery), let battery = review.battery {
                tile(.battery, value: battery.healthLabel, detail: "de sa capacité d'origine")
            }
        }
    }

    private var activeProtections: Int { review.protections.count { $0.level == .safe } }
    private var protectionColor: Color { review.protections.contains(where: \.needsAttention) ? .caution : .safe }

    private func tile(_ section: AppSection, value: String, detail: LocalizedStringResource, color: Color = .brandSoft) -> some View {
        TileButton { state.section = section } tile: {
            StatTile(title: section.title, value: value, detail: String(localized: detail), symbol: section.symbol, color: color)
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
        case .diskSpace: .storage(.applications)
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
