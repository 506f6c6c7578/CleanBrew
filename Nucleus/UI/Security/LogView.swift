import NucleusCore
import SwiftUI

private struct LogFilter: Equatable {
    enum Scope: CaseIterable, Identifiable {
        case all
        case problems
        case simulations

        var id: Self { self }

        var title: LocalizedStringResource {
            switch self {
            case .all: "Toutes les opérations"
            case .problems: "Avec des problèmes"
            case .simulations: "Simulations"
            }
        }
    }

    var search = ""
    var scope = Scope.all
    var category: LogCategory?

    nonisolated func apply(to records: [LogRecord]) async -> [LogRecord] {
        records.filter { record in
            let isInScope = switch scope {
            case .all: true
            case .problems: record.hasProblem
            case .simulations: record.isSimulation
            }
            return isInScope && (category == nil || record.category == category) && record.matches(search)
        }
    }
}

struct LogView: View {
    private struct Query: Equatable {
        let filter: LogFilter
        let records: [LogRecord]
    }

    @Environment(AppState.self) private var state
    @State private var records: [LogRecord] = []
    @State private var visible: [LogRecord] = []
    @State private var filter = LogFilter()
    @State private var isLoading = true
    @State private var selected: LogRecord?
    @State private var exported: ExportedDocument?
    @State private var isExporting = false
    @State private var isConfirmingRemoval = false

    var body: some View {
        VStack(spacing: 0) {
            SectionHeader(explanation: "Suppressions, commandes, modifications et erreurs de l'application et du terminal, avec la sortie complète. Gardé \(ActivityLog.retentionDays) jours sur ce Mac.") {
                Button("Exporter...") { Task { await export() } }
                    .help("Votre dossier personnel est remplacé par ~ et les secrets sont masqués.")
                    .disabled(visible.isEmpty)
                Button("Effacer...") { isConfirmingRemoval = true }.disabled(records.isEmpty || state.isBusy)
            }
            filters
            Divider()
            content.loading(isLoading ? Activity(title: "Lecture du journal...") : nil)
        }
        .searchable(text: $filter.search, prompt: "Opération, chemin ou message")
        .task(id: state.isBusy) { await load() }
        .task(id: Query(filter: filter, records: records)) {
            let matches = await filter.apply(to: records)
            if !Task.isCancelled { visible = matches }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task { await load() }
        }
        .sheet(item: $selected) { LogDetailView(record: $0) }
        .fileExporter(isPresented: $isExporting, document: exported, contentType: .plainText, defaultFilename: "Nucleus") { result in
            if case let .failure(error) = result { state.report(error, title: "Export impossible") }
        }
        .confirmationDialog("Effacer le journal ?", isPresented: $isConfirmingRemoval) {
            Button("Effacer définitivement", role: .destructive) { Task { await removeAll() } }
            Button("Annuler", role: .cancel) {}
        } message: {
            Text("Le journal est supprimé sans passer par la Corbeille. Vos suppressions et modifications système restent restaurables depuis les autres onglets.")
        }
    }

    private var filters: some View {
        HStack(spacing: 12) {
            Group {
                Picker("Affichage", selection: $filter.scope) { ForEach(LogFilter.Scope.allCases) { Text($0.title).tag($0) } }
                Picker("Catégorie", selection: $filter.category) {
                    Text("Toutes les catégories").tag(LogCategory?.none)
                    Divider()
                    ForEach(LogCategory.allCases.filter { category in records.contains { $0.category == category } }) {
                        Text($0.title).tag(LogCategory?.some($0))
                    }
                }
            }
            .labelsHidden()
            .fixedSize()
            Spacer(minLength: 8)
            Text("\(visible.count) opérations").font(.callout).monospacedDigit().foregroundStyle(.secondary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    @ViewBuilder
    private var content: some View {
        if visible.isEmpty, !filter.search.isEmpty {
            EmptySearchView(search: $filter.search)
        } else if visible.isEmpty {
            EmptyStateView(
                title: "Aucune opération",
                symbol: "text.alignleft",
                message: "Les suppressions, les commandes Homebrew, les simulations et les erreurs apparaîtront ici."
            )
        } else {
            List(visible) { record in
                Button { selected = record } label: { LogRow(record: record) }.buttonStyle(.plain)
            }
            .listStyle(.inset)
        }
    }

    private func load() async {
        records = await state.log.records()
        isLoading = false
    }

    private func export() async {
        exported = ExportedDocument(data: await Self.report(of: visible.reversed()))
        isExporting = true
    }

    private func removeAll() async {
        do { try await state.log.removeAll() } catch { state.report(error) }
        await load()
    }

    private nonisolated static func report(of records: [LogRecord]) async -> Data {
        Data(LogReport.text(of: records).utf8)
    }
}

private struct LogRow: View {
    let record: LogRecord

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(record.category.title).fontWeight(.medium)
                    LogBadges(record: record)
                }
                if !record.subject.isEmpty {
                    Text(record.subject)
                        .font(.technical)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .help(record.subject)
                }
            }
            Spacer(minLength: 8)
            Text(record.date.formatted(date: .abbreviated, time: .standard)).font(.caption).foregroundStyle(.secondary)
            RowChevron()
        }
        .padding(.vertical, 3)
        .contentShape(.rect)
    }
}

private struct LogBadges: View {
    let record: LogRecord

    var body: some View {
        Badge(text: record.status.label, color: record.status.color)
        if record.isSimulation { Badge(text: "Simulation", color: .brandSoft) }
        if record.source == .terminal { Badge(text: record.source.label, color: .secondary) }
    }
}

private struct LogDetailView: View {
    @Environment(\.dismiss) private var dismiss
    let record: LogRecord

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(record.category.title).font(.headline)
                        LogBadges(record: record)
                    }
                    if !record.subject.isEmpty {
                        Text(record.subject).font(.technical).foregroundStyle(.secondary).textSelection(.enabled).lineLimit(3)
                    }
                    Text(timing).font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                CopyButton(title: "Copier le contenu", text: LogReport.text(of: [record]))
            }
            .padding(16)
            Divider()
            if record.entries.isEmpty {
                EmptyStateView(title: "Aucun détail enregistré", symbol: "text.alignleft")
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 4) {
                        ForEach(record.entries.indices, id: \.self) { LogEntryRow(entry: record.entries[$0]) }
                    }
                    .padding(16)
                }
            }
            Divider()
            HStack {
                Spacer()
                Button("Fermer") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            .padding(16)
        }
        .frame(width: 760, height: 560)
    }

    private var timing: String {
        let duration = record.duration.map { $0.formatted(.units(allowed: [.hours, .minutes, .seconds], width: .narrow, fractionalPart: .show(length: 1))) }
        return ([record.date.formatted(date: .long, time: .standard)] + [duration].compactMap { $0 }).joined(separator: ", ")
    }
}

private struct LogEntryRow: View {
    let entry: LogRecord.Entry

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(entry.date.formatted(date: .omitted, time: .standard)).foregroundStyle(.tertiary)
            Text(entry.line.label)
                .foregroundStyle(entry.line.color)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(.technical)
    }
}

extension LogRecord.Status {
    var symbol: String {
        switch self {
        case .succeeded: "checkmark"
        case .partial, .unfinished: "exclamationmark"
        case .failed: "xmark"
        case .cancelled: "stop"
        }
    }

    var color: Color {
        switch self {
        case .succeeded: .safe
        case .partial, .unfinished: .caution
        case .failed: .critical
        case .cancelled: .secondary
        }
    }
}

private extension LogLine {
    var color: Color {
        switch kind {
        case .output, .removed, .simulated, .created: .primary
        case .missing: .secondary
        case .refused: .caution
        case .failed, .problem: .critical
        }
    }
}
