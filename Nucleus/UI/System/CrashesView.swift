import Charts
import NucleusCore
import SwiftUI

extension ScanModel where Value == [CrashingProgram] {
    func scan(_ state: AppState) async {
        await scan(state) { await CrashReportService().programs(progress: $0) }
    }
}

struct CrashesView: View {
    @Environment(AppState.self) private var state
    @Environment(ScanModel<[CrashingProgram]>.self) private var model
    @State private var showsMacOS = false
    @State private var expanded: Set<CrashingProgram.ID> = []

    var body: some View {
        VStack(spacing: 0) {
            SectionHeader(explanation: "Plantages notés par macOS, qui efface lui-même les plus anciens. Si une application revient souvent, mettez-la à jour ou réinstallez-la.") {
                Toggle("Afficher macOS", isOn: $showsMacOS).toggleStyle(.switch).controlSize(.small).tint(.brand)
                Button("Actualiser", systemImage: "arrow.clockwise") { Task { await model.scan(state) } }.disabled(model.isScanning)
            }
            content.loading(model.isScanning && !model.hasScanned ? Activity(title: "Lecture des rapports...", progress: model.progress) : nil)
        }
        .task { await model.scan(state) }
    }

    @ViewBuilder
    private var content: some View {
        if programs.isEmpty, model.hasScanned {
            EmptyStateView(title: "Aucun plantage", symbol: "checkmark.circle", message: "macOS n'a noté aucun plantage récent.")
        } else {
            List {
                CrashChart(reports: programs.flatMap(\.reports)).listRowSeparator(.hidden)
                ForEach(programs) { program in
                    DisclosureGroup(isExpanded: isExpanded(program)) {
                        ForEach(program.reports, content: row)
                    } label: {
                        row(for: program)
                    }
                }
            }
            .listStyle(.inset)
        }
    }

    private var programs: [CrashingProgram] { (model.value ?? []).filter { showsMacOS || !$0.isFromMacOS } }

    private func isExpanded(_ program: CrashingProgram) -> Binding<Bool> {
        Binding { expanded.contains(program.id) } set: { if $0 { expanded.insert(program.id) } else { expanded.remove(program.id) } }
    }

    private func row(for program: CrashingProgram) -> some View {
        ItemRow(icon: program.location.map { .file($0) } ?? .symbol("terminal", .secondary), title: program.name) {
            if program.isFrequent() { Badge(text: "Fréquent", color: .caution) }
        } detail: {
            Text("dernier plantage le \(program.lastDate.formatted(date: .abbreviated, time: .shortened))")
        } trailing: {
            Text("\(program.reports.count) plantages").monospacedDigit().foregroundStyle(.secondary)
        }
        .contentShape(.rect)
        .onTapGesture { isExpanded(program).wrappedValue.toggle() }
        .contextMenu { if let location = program.location { FinderButton(url: location) } }
    }

    private func row(for report: CrashReport) -> some View {
        HStack(spacing: 10) {
            Text(report.date.formatted(date: .abbreviated, time: .shortened)).monospacedDigit()
            Text(report.cause.label).foregroundStyle(.secondary)
            Spacer(minLength: 8)
            if let version = report.version { Text(verbatim: version).font(.technical).foregroundStyle(.tertiary) }
            Button("Ouvrir le rapport", systemImage: "doc.text.magnifyingglass") { NSWorkspace.shared.open(report.url) }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .help("Ouvrir le rapport dans Console")
        }
        .font(.callout)
        .lineLimit(1)
        .padding(.vertical, 2)
        .contextMenu { FinderButton(url: report.url) }
    }
}

private struct CrashChart: View {
    private struct Day: Identifiable {
        let date: Date
        let count: Int

        var id: Date { date }
    }

    private static let shownDays = 14
    private static let dayLabel = String(localized: "Jour")
    private static let countLabel = String(localized: "Plantages")

    let reports: [CrashReport]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Ces deux dernières semaines").font(.headline)
            Chart(days) { day in
                BarMark(x: .value(Self.dayLabel, day.date, unit: .day), y: .value(Self.countLabel, day.count), width: .ratio(0.6))
                    .cornerRadius(3)
                    .foregroundStyle(.brandSoft)
                    .accessibilityLabel(day.date.formatted(date: .long, time: .omitted))
                    .accessibilityValue(day.count.formatted())
            }
            .chartYAxis { AxisMarks(values: .automatic(desiredCount: 3)) }
            .chartYScale(domain: 0 ... max(3, days.map(\.count).max() ?? 0))
            .chartXAxis { AxisMarks(values: .stride(by: .day, count: 2)) { AxisValueLabel(format: .dateTime.day().month(.abbreviated), centered: true) } }
            .frame(height: 120)
        }
        .padding(14)
        .card()
        .padding(.vertical, 8)
    }

    private var days: [Day] {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        let counts = Dictionary(grouping: reports) { calendar.startOfDay(for: $0.date) }.mapValues(\.count)
        return (0 ..< Self.shownDays).reversed().compactMap { offset in
            calendar.date(byAdding: .day, value: -offset, to: today).map { Day(date: $0, count: counts[$0] ?? 0) }
        }
    }
}
