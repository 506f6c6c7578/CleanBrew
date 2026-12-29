import NucleusCore
import SwiftUI

extension ScanModel where Value == StorageBreakdown {
    func scan(_ state: AppState) async {
        await scan(state) { try await StorageBreakdown.measure(progress: $0) }
    }
}

@MainActor
struct StorageSurvey {
    struct Source: Identifiable {
        let tab: StorageTab
        let symbol: String
        let detail: LocalizedStringResource
        let isRecreatable: Bool
        let size: Int64?
        let isScanning: Bool
        let scan: (AppState) async -> Void

        var id: StorageTab { tab }
    }

    let caches: CachesModel
    let developerCaches: DeveloperCachesModel
    let projects: ProjectArtifactsModel
    let largeFiles: LargeFilesModel
    let toolchains: ToolchainsModel
    let models: AIModelsModel

    var sources: [Source] {
        [
            source(.applications, "shippingbox", "Fichiers que les applications recréent seules", true, caches.cleanup, caches.scan),
            source(.development, "hammer", "Caches de Xcode, npm, pip et des autres outils", true, developerCaches.cleanup, developerCaches.scan),
            source(.projects, "folder", "Dépendances à réinstaller avant de reprendre un projet", true, projects.cleanup, projects.scan),
            source(.largeFiles, "doc", "Vos fichiers personnels, à trier vous-même", false, largeFiles.cleanup, largeFiles.scan),
            source(.toolchains, "terminal", "Versions installées par nvm et pyenv", false, toolchains.cleanup, toolchains.scan),
            source(.models, "brain", "Modèles à télécharger de nouveau si besoin", false, models.cleanup, models.scan),
        ]
    }

    var isScanning: Bool { sources.contains(where: \.isScanning) }

    var recreatableSize: Int64? {
        guard let caches = ReclaimableSpace(caches: caches, developerCaches: developerCaches).size, projects.cleanup.hasScanned else { return nil }
        return caches + projects.cleanup.items.reduce(0) { $0 + $1.size }
    }

    func scan(_ state: AppState) async {
        for source in sources { await source.scan(state) }
    }

    private func source<Item>(
        _ tab: StorageTab, _ symbol: String, _ detail: LocalizedStringResource, _ isRecreatable: Bool, _ cleanup: CleanupModel<Item>,
        _ scan: @escaping (AppState) async -> Void
    ) -> Source {
        Source(
            tab: tab, symbol: symbol, detail: detail, isRecreatable: isRecreatable,
            size: cleanup.hasScanned ? cleanup.items.compactMap(\.measuredSize).reduce(0, +) : nil,
            isScanning: cleanup.isScanning, scan: scan
        )
    }
}

struct StorageSummaryView: View {
    @Environment(AppState.self) private var state
    let survey: StorageSurvey

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(spacing: 12) {
                    BreakdownCard()
                    if state.recovery != nil { RecoveryCard() }
                }
                Opportunities(survey: survey)
                CapacityHistorySection()
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct BreakdownCard: View {
    @Environment(AppState.self) private var state
    @Environment(ScanModel<StorageBreakdown>.self) private var model
    @State private var capacity: VolumeCapacity?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                SymbolTile(symbol: "internaldrive", length: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text(capacity?.availableLabel ?? "—").font(.title3.weight(.semibold))
                    if let capacity {
                        Text("Capacité totale : \(capacity.total.formatted(.byteCount(style: .file)))").foregroundStyle(.secondary)
                    }
                }
                .lineLimit(1)
                Spacer(minLength: 8)
                actions
            }
            if let progress = model.progress {
                WorkProgressView(progress: progress)
            } else if let capacity {
                SegmentBar(parts: parts(of: capacity))
            }
            if let note { Text(note).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
        }
        .padding(16)
        .card()
        .task(id: state.isCleaning) { capacity = await Self.readCapacity() }
    }

    private var actions: some View {
        HStack(spacing: 8) {
            if state.settings.isVisible(.diskMap) { Button("Carte du disque") { state.section = .diskMap } }
            Button(model.value == nil ? "Mesurer la répartition" : "Mesurer à nouveau") { Task { await model.scan(state) } }
                .disabled(model.isScanning)
        }
    }

    private var note: String? {
        if let problem = model.problem { return problem.localizedDescription }
        guard let breakdown = model.value, !model.isScanning else { return nil }
        return breakdown.isPartial ? String(localized: "Mesure partielle : macOS n'a pas laissé lire certains dossiers. Leur taille est comptée dans « macOS et le reste ».") : nil
    }

    private func parts(of capacity: VolumeCapacity) -> [SegmentBar.Part] {
        guard let breakdown = model.value else { return capacity.parts(reclaimable: 0) }
        return breakdown.parts.map { SegmentBar.Part(title: $0.category.title, size: $0.size, color: $0.category.color) } + [capacity.availablePart]
    }

    private nonisolated static func readCapacity() async -> VolumeCapacity? { .current() }
}

private struct Opportunities: View {
    @Environment(AppState.self) private var state
    let survey: StorageSurvey

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            VStack(alignment: .leading, spacing: 10) {
                section("Ce qui peut être recréé", isRecreatable: true)
                Text(estimate).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            section("À trier vous-même", isRecreatable: false)
        }
    }

    private var estimate: LocalizedStringResource {
        guard let size = survey.recreatableSize else { return "Rien n'est supprimé depuis cette page : chaque bouton ouvre la liste à vérifier." }
        return "Environ \(size.formatted(.byteCount(style: .file))) récupérables. C'est une estimation : l'espace n'est libéré qu'une fois la Corbeille vidée, et macOS peut en garder une partie dans ses instantanés."
    }

    private func section(_ title: LocalizedStringResource, isRecreatable: Bool) -> some View {
        CardSection(title: title, items: survey.sources.filter { $0.isRecreatable == isRecreatable }) { source in
            CardRow(symbol: source.symbol, color: .brandSoft, title: String(localized: name(of: source)), detail: String(localized: source.detail)) {
                if source.isScanning {
                    ProgressView().controlSize(.small)
                } else if let size = source.size {
                    SizeText(size: size).font(.callout)
                    Button("Examiner") { state.show(source.tab) }.accessibilityLabel("Examiner : \(String(localized: name(of: source)))")
                } else {
                    Button("Analyser") { Task { await source.scan(state) } }
                        .accessibilityLabel("Analyser : \(String(localized: name(of: source)))")
                }
            }
        }
    }

    private func name(of source: StorageSurvey.Source) -> LocalizedStringResource { AppPage.storage(source.tab).title }
}

private struct CapacityHistorySection: View {
    @Environment(AppState.self) private var state
    @State private var samples: [CapacitySample] = []
    @State private var isConfirmingRemoval = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Évolution de l'espace disponible").font(.headline)
                Spacer()
                Toggle("Garder un relevé par jour", isOn: Binding { state.settings.tracksCapacity } set: { setTracking($0) })
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .tint(.brand)
            }
            if state.settings.tracksCapacity, samples.count > 1, let total = samples.last?.total {
                HistoryChart(
                    points: samples.map { HistoryChart.Point(date: $0.date, value: Double($0.available)) },
                    domain: 0 ... Double(max(total, samples.map(\.available).max() ?? 0)),
                    label: "Disponible",
                    axisFormat: Self.size,
                    valueFormat: Self.size
                )
            } else {
                Text(explanation).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .task { await load() }
        .confirmationDialog("Arrêter le suivi ?", isPresented: $isConfirmingRemoval) {
            Button("Arrêter et effacer", role: .destructive) { Task { await stop() } }
            Button("Annuler", role: .cancel) {}
        } message: {
            Text("Les relevés enregistrés sur ce Mac seront effacés définitivement.")
        }
    }

    private var explanation: LocalizedStringResource {
        state.settings.tracksCapacity
            ? "La courbe apparaîtra dès le deuxième jour. Nucleus fait un relevé par jour, quand il est ouvert."
            : "Nucleus peut noter l'espace disponible une fois par jour. Les relevés restent sur ce Mac, pendant \(CapacityHistory.retentionDays) jours au plus."
    }

    private static func size(_ value: Double) -> String { Int64(value).formatted(.byteCount(style: .file)) }

    private func setTracking(_ isEnabled: Bool) {
        guard isEnabled || samples.isEmpty else { return isConfirmingRemoval = true }
        state.settings.tracksCapacity = isEnabled
        Task { await load() }
    }

    private func stop() async {
        do {
            try await state.capacityHistory.removeAll()
            state.settings.tracksCapacity = false
        } catch {
            state.report(error)
        }
        await load()
    }

    private func load() async {
        await state.recordCapacity()
        samples = await state.capacityHistory.samples()
    }
}

private extension StorageBreakdown.Category {
    var color: Color {
        switch self {
        case .applications: .brand
        case .personalFiles: .safe
        case .applicationData: .caution
        case .otherFolders: .brandSoft.opacity(0.55)
        case .remainder: .secondary.opacity(0.6)
        }
    }
}
