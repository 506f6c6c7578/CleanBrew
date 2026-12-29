import AppKit
import NucleusCore
import Observation
import SwiftUI

@MainActor
@Observable
final class MetadataModel {
    private(set) var reports: [MetadataReport] = []
    private(set) var copies: [MetadataReport.ID: URL] = [:]
    private(set) var problems: [CleaningOutcome] = []
    private(set) var progress: WorkProgress?

    private let cleaner = MetadataCleaner()

    var isWorking: Bool { progress != nil }
    var pending: [MetadataReport] { reports.filter { copies[$0.id] == nil } }

    func add(_ urls: [URL], _ state: AppState) async {
        await work(state) { [known = Set(reports.map(\.id))] progress in
            let results = await Self.map(urls.filter { !known.contains($0.path) }, progress, cleaner.inspect)
            reports += results.compactMap { try? $0.result.get() }
            problems = Self.problems(in: results)
        }
    }

    func makeCopies(_ state: AppState) async {
        let names = pending.map(\.url.lastPathComponent).joined(separator: ", ")
        guard !state.settings.isDryRun else {
            await state.log.record(.metadata, names, isSimulation: true) { _ in }
            state.alert = AlertContent(title: "Simulation", message: "\(pending.count) copies seraient créées. Rien n'a été modifié.")
            return
        }
        await work(state) { progress in
            await state.log.record(.metadata, names) { log in
                let results = await Self.map(pending.map(\.url), progress, cleaner.makeCleanCopy)
                for (url, result) in results { copies[url.path] = try? result.get() }
                problems = Self.problems(in: results)
                await log.write(results.compactMap { try? $0.result.get() }.map { LogLine(.created, $0.path) })
                await log.write(problems)
            }
        }
    }

    func clear() {
        reports = []
        copies = [:]
        problems = []
    }

    private func work(_ state: AppState, _ operation: (WorkProgress) async -> Void) async {
        guard !isWorking else { return }
        let progress = WorkProgress()
        self.progress = progress
        let work = BackgroundWork(page: .section(.metadata), progress: progress)
        state.begin(work)
        await operation(progress)
        self.progress = nil
        state.end(work, with: Toast(message: String(localized: "Métadonnées : traitement terminé"), isProblem: !problems.isEmpty, problems: problems))
    }

    private nonisolated static func map<Output: Sendable>(
        _ urls: [URL], _ progress: WorkProgress, _ transform: @escaping @Sendable (URL) throws -> Output
    ) async -> [(url: URL, result: Result<Output, any Error>)] {
        await urls.concurrentCompactMap(progress: progress) { url in (url: url, result: Result { try transform(url) }) }
    }

    private static func problems<Output>(in results: [(url: URL, result: Result<Output, any Error>)]) -> [CleaningOutcome] {
        results.compactMap { url, result in
            guard case let .failure(error) = result else { return nil }
            return CleaningOutcome(url: url, result: .failed(error.localizedDescription))
        }
    }
}

struct MetadataView: View {
    @Environment(AppState.self) private var state
    @Environment(MetadataModel.self) private var model
    @State private var isChoosingFiles = false
    @State private var isTargeted = false

    var body: some View {
        VStack(spacing: 0) {
            SectionHeader(explanation: "Prépare des fichiers à partager. Vos originaux ne changent pas : Nucleus crée une copie à côté de chacun.") {
                if !model.reports.isEmpty { Button("Vider la liste", action: model.clear).disabled(model.isWorking) }
                Button("Ajouter des fichiers...", systemImage: "plus") { isChoosingFiles = true }.disabled(model.isWorking)
            }
            content
                .overlay { if isTargeted { RoundedRectangle(cornerRadius: 10).strokeBorder(.brand, lineWidth: 2).padding(6) } }
                .dropDestination(for: URL.self) { urls, _ in
                    Task { await model.add(urls, state) }
                    return !urls.isEmpty
                } isTargeted: { isTargeted = $0 }
            if !model.problems.isEmpty { ProblemList(problems: model.problems).padding(16) }
            if !model.reports.isEmpty { actionBar }
        }
        .loading(model.progress.map { Activity(title: "Traitement des fichiers...", progress: $0) })
        .fileImporter(isPresented: $isChoosingFiles, allowedContentTypes: [.image, .audiovisualContent, .pdf, .plainText], allowsMultipleSelection: true) { result in
            if case let .success(urls) = result { Task { await model.add(urls, state) } }
        }
    }

    @ViewBuilder
    private var content: some View {
        if model.reports.isEmpty {
            EmptyStateView(
                title: "Glissez des fichiers ici",
                symbol: AppSection.metadata.symbol,
                message: "Photos JPEG, PNG, HEIC et TIFF : position GPS, dates, appareil et auteur. PDF : titre, auteur, dates, logiciel et versions précédentes. Vidéos, sons et textes : seulement les attributs ajoutés par macOS, comme l'adresse de téléchargement."
            )
        } else {
            List(model.reports, rowContent: row).listStyle(.inset)
        }
    }

    private var actionBar: some View {
        VStack(spacing: 0) {
            Divider()
            HStack {
                Text("Les photos HEIC sont réencodées en haute qualité, sans la vidéo Live Photo ni la profondeur.").font(.callout).foregroundStyle(.secondary)
                Spacer(minLength: 8)
                Button(state.settings.isDryRun ? "Simuler" : "Créer les copies") { Task { await model.makeCopies(state) } }
                    .prominent()
                    .disabled(model.pending.isEmpty || model.isWorking)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .background(.bar)
    }

    private func row(for report: MetadataReport) -> some View {
        HStack(spacing: RowIconView.spacing) {
            AppIcon(url: report.url, length: RowIconView.length)
            VStack(alignment: .leading, spacing: 3) {
                Text(report.url.lastPathComponent).fontWeight(.medium)
                HStack(spacing: 6) {
                    ForEach(report.findings, id: \.self) { Badge(text: $0.label, color: $0 == .location ? .critical : .caution) }
                    if !report.attributes.isEmpty {
                        Badge(text: "\(report.attributes.count) attributs macOS", color: .secondary).help(report.attributes.joined(separator: "\n"))
                    }
                    if report.isClean { Badge(text: "Rien à retirer", color: .safe) }
                    if !report.isContentExamined {
                        Badge(text: "Contenu non examiné", color: .caution)
                            .help("Seuls les attributs ajoutés par macOS sont retirés. Le contenu peut encore indiquer un auteur, une date ou un lieu.")
                    }
                }
            }
            .lineLimit(1)
            Spacer(minLength: 8)
            if let copy = model.copies[report.id] {
                Label("Copie créée", systemImage: "checkmark.circle.fill").foregroundStyle(report.isContentExamined ? .safe : .secondary)
                FinderButton(url: copy).controlSize(.small)
            }
        }
        .padding(.vertical, 4)
        .alignmentGuide(.listRowSeparatorLeading) { _ in RowIconView.length + RowIconView.spacing }
    }
}
