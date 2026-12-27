import AppKit
import NucleusCore
import Observation
import SwiftUI

@MainActor
@Observable
final class ProcessesModel {
    private static let hiddenPause = Duration.seconds(2)

    private(set) var activities: [ProcessActivity] = []
    private(set) var isFirstLoad = true
    private(set) var stoppingID: ProcessActivity.ID?

    func watch(_ state: AppState) async {
        while !Task.isCancelled {
            guard NSApplication.shared.occlusionState.contains(.visible) else {
                try? await Task.sleep(for: Self.hiddenPause)
                continue
            }
            guard await refresh(state) else { return }
        }
    }

    func stop(_ activity: ProcessActivity, method: ProcessStopService.Method, _ state: AppState) async {
        guard stoppingID == nil else { return }
        stoppingID = activity.id
        defer { stoppingID = nil }
        let process = activity.process
        let isDryRun = state.settings.isDryRun
        let outcome = await state.track(.processes, process.logName, isSimulation: isDryRun, failure: "Arrêt impossible") { log in
            let outcome = try await ProcessStopService().stop(process, method: method, dryRun: isDryRun)
            await log.write([outcome.logLine(for: process)])
            return outcome
        }
        switch outcome {
        case .simulated: state.alert = AlertContent(title: "Simulation", message: "\(process.name) serait arrêté. Rien n'a été modifié.")
        case .stopped: activities.removeAll { $0.id == activity.id }
        case .stillRunning: state.alert = .stillRunning(process)
        case nil: break
        }
    }

    private func refresh(_ state: AppState) async -> Bool {
        do {
            activities = try await ProcessMonitor().sample()
            isFirstLoad = false
            return true
        } catch is CancellationError {
            return false
        } catch {
            isFirstLoad = false
            state.report(error, title: "Processus indisponibles")
            return false
        }
    }
}

struct ProcessesView: View {
    @Environment(AppState.self) private var state
    @State private var model = ProcessesModel()
    @State private var search = ""
    @State private var showsMacOS = false
    @State private var sortOrder = [KeyPathComparator(\ProcessActivity.processorUsage, order: .reverse)]
    @State private var pendingStop: ProcessActivity?

    var body: some View {
        VStack(spacing: 0) {
            SectionHeader(explanation: "Mesures actualisées en continu tant que cette section est ouverte. 100 % correspond à un cœur du processeur.") {
                Toggle("Afficher macOS", isOn: $showsMacOS).toggleStyle(.switch).controlSize(.small).tint(.brand)
            }
            content
        }
        .loading(model.isFirstLoad ? Activity(title: "Mesure des processus...") : nil)
        .searchable(text: $search, prompt: "Processus ou PID")
        .task { await model.watch(state) }
        .stopConfirmation($pendingStop, process: \.process) { activity, method in
            Task { await model.stop(activity, method: method, state) }
        }
    }

    @ViewBuilder
    private var content: some View {
        if rows.isEmpty, !search.isEmpty {
            EmptySearchView(search: $search)
        } else {
            table
        }
    }

    private var table: some View {
        Table(rows, sortOrder: $sortOrder) {
            TableColumn("Processus", value: \.sortName) { ProcessLabel(process: $0.process) }
                .width(min: 180, ideal: 300)
            TableColumn("PID", value: \.id) { activity in
                Text(verbatim: "\(activity.id)").font(.technical).foregroundStyle(.secondary).textSelection(.enabled)
            }
            .width(min: 50, ideal: 60)
            TableColumn("Processeur", value: \.processorUsage) { Text($0.usageLabel).monospacedDigit() }
                .width(min: 74, ideal: 84)
            TableColumn("Mémoire", value: \.memory) { SizeText(size: $0.memory) }
                .width(min: 70, ideal: 80)
            TableColumn("Écriture disque", value: \.sortWrites) { activity in
                Text(activity.writesLabel ?? "—")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .help(activity.writesPerSecond == nil ? "macOS ne donne pas cette mesure pour ce processus" : "")
            }
            .width(min: 90, ideal: 100)
            TableColumn("Action") { activity in
                StopButton(process: activity.process, isStopping: model.stoppingID == activity.id, isDisabled: model.stoppingID != nil) {
                    pendingStop = activity
                }
            }
            .width(min: 80, ideal: 90)
        }
        .alternatingRowBackgrounds(.disabled)
    }

    private var rows: [ProcessActivity] {
        model.activities
            .filter { showsMacOS || $0.process.protection != .macOS }
            .filter { search.isEmpty || $0.process.name.localizedCaseInsensitiveContains(search) || String($0.id) == search }
            .sorted(using: sortOrder)
    }
}

private extension ProcessActivity {
    var sortName: String { process.name.lowercased() }
    var sortWrites: Int64 { writesPerSecond ?? -1 }
}
