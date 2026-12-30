import NucleusCore
import Observation
import SwiftUI

struct OpenedArchive: Identifiable {
    let listing: ArchiveListing
    var password: String?
    var folder = ""
    var selection: Set<ArchiveNode.ID> = []

    var id: URL { listing.archive.url }
    var name: String { id.lastPathComponent }
}

struct ArchiveResult {
    let message: String
    var url: URL?
    var problems: [CleaningOutcome] = []
}

@MainActor
final class PasswordRequest: Identifiable {
    let name: String
    let isRetry: Bool
    private var continuation: CheckedContinuation<String?, Never>?

    init(name: String, isRetry: Bool, continuation: CheckedContinuation<String?, Never>) {
        self.name = name
        self.isRetry = isRetry
        self.continuation = continuation
    }

    func answer(_ password: String?) {
        continuation?.resume(returning: password)
        continuation = nil
    }
}

@MainActor
@Observable
final class ArchivesModel {
    struct Draft: Identifiable {
        let id = UUID()
        var sources: [URL]
    }

    private(set) var archives: [OpenedArchive] = []
    var currentID: OpenedArchive.ID?
    var destination: URL?
    var draft: Draft?
    var passwordRequest: PasswordRequest?
    var previewedFile: URL? { didSet { if previewedFile == nil { discardPreview() } } }
    private(set) var result: ArchiveResult?
    private(set) var activity: Activity?

    @ObservationIgnored private let service: ArchiveService
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var preview: ArchivePreview?
    @ObservationIgnored private var waitingURLs: [URL] = []

    init(service: ArchiveService = ArchiveService()) {
        self.service = service
    }

    var isWorking: Bool { activity != nil }

    var current: OpenedArchive? {
        get { archives.first { $0.id == currentID } }
        set {
            guard let newValue, let index = archives.firstIndex(where: { $0.id == newValue.id }) else { return }
            archives[index] = newValue
        }
    }

    func receive(_ urls: [URL], _ state: AppState) {
        if urls.allSatisfy(ArchiveFile.isArchive) {
            Task { await open(urls, state) }
        } else {
            prepareArchive(of: urls)
        }
    }

    func prepareArchive(of urls: [URL]) {
        guard !urls.isEmpty else { return }
        draft = Draft(sources: urls)
    }

    func open(_ urls: [URL], _ state: AppState) async {
        guard !isWorking else { return waitingURLs += urls }
        await work("Lecture de l'archive...", state) { [self] _ in
            for url in Self.distinctArchives(urls) {
                do {
                    let (listing, password) = try await unlocking(url.lastPathComponent, nil) { try await service.open(url, password: $0) }
                    archives.removeAll { $0.id == listing.archive.url }
                    archives.append(OpenedArchive(listing: listing, password: password))
                    currentID = listing.archive.url
                    result = nil
                } catch let error as ArchiveError {
                    state.report(error, title: "\(url.lastPathComponent) ne s'ouvre pas")
                }
            }
            return nil
        }
    }

    func close(_ archive: OpenedArchive) {
        archives.removeAll { $0.id == archive.id }
        if currentID == archive.id { currentID = archives.last?.id }
        result = nil
    }

    func test(_ archive: OpenedArchive, _ state: AppState) async {
        await work("Vérification de l'archive...", state) { [self] progress in
            do {
                let (_, password) = try await unlocking(archive.name, archive.password) {
                    if archive.listing.isEncrypted, $0 == nil { throw ArchiveError.passwordRequired }
                    try await service.test(archive.listing.archive, password: $0, progress: progress)
                }
                remember(password, for: archive)
                return ArchiveResult(message: String(localized: "\(archive.name) est complète et lisible"))
            } catch let error as ArchiveError {
                state.report(error, title: "\(archive.name) n'a pas passé la vérification")
                return nil
            }
        }
    }

    func folder(for archive: OpenedArchive) -> URL { destination ?? archive.id.deletingLastPathComponent() }

    func extract(_ archive: OpenedArchive, selection: Set<ArchiveNode.ID>?, _ state: AppState) async {
        let folder = folder(for: archive)
        guard !state.settings.isDryRun else {
            let planned = service.plannedDestination(of: archive.listing, selection: selection, in: folder)
            return await simulate(archive.name, message: "L'archive serait extraite dans \(planned.abbreviatedPath). Rien n'a été modifié.", state)
        }
        await work("Extraction en cours...", state) { [self] progress in
            let extraction = await state.track(.archives, archive.name, failure: "\(archive.name) n'a pas été extraite") { log in
                let (extraction, password) = try await unlocking(archive.name, archive.password) {
                    try await service.extract(archive.listing, selection: selection, password: $0, to: folder, progress: progress, log: log)
                }
                remember(password, for: archive)
                return extraction
            }
            return extraction.map { extraction in
                ArchiveResult(
                    message: String(localized: "\(extraction.fileCount) fichiers extraits dans \(extraction.url.lastPathComponent)"),
                    url: extraction.url, problems: extraction.problems
                )
            }
        }
    }

    func create(_ recipe: ArchiveRecipe, from sources: [URL], in folder: URL, _ state: AppState) async {
        guard !state.settings.isDryRun else {
            do {
                let planned = try service.plannedArchive(recipe, in: folder)
                await simulate(planned.lastPathComponent, message: "L'archive \(planned.abbreviatedPath) serait créée. Rien n'a été modifié.", state)
            } catch {
                state.report(error)
            }
            return
        }
        let name = recipe.name + "." + recipe.format.rawValue
        await work("Création de l'archive...", state) { [self] progress in
            let files = await state.track(.archives, name, failure: "\(name) n'a pas été créée") { log in
                try await service.create(recipe, from: sources, in: folder, progress: progress, log: log)
            }
            return files?.first.map { ArchiveResult(message: String(localized: "\($0.lastPathComponent) : archive créée et vérifiée"), url: $0) }
        }
    }

    func preview(_ node: ArchiveNode, of archive: OpenedArchive, _ state: AppState) async {
        await work("Préparation de l'aperçu...", state) { [self] _ in
            do {
                let (preview, password) = try await unlocking(archive.name, archive.password) {
                    try await service.preview(node, of: archive.listing, password: $0)
                }
                remember(password, for: archive)
                discardPreview()
                self.preview = preview
                previewedFile = preview.file
            } catch let error as ArchiveError {
                state.report(error, title: "Aperçu impossible")
            }
            return nil
        }
    }

    func stop() {
        task?.cancel()
        passwordRequest?.answer(nil)
        passwordRequest = nil
    }

    func dismissResult() {
        result = nil
    }

    private func discardPreview() {
        guard let preview else { return }
        self.preview = nil
        Task { await preview.remove() }
    }

    private func remember(_ password: String?, for archive: OpenedArchive) {
        guard let index = archives.firstIndex(where: { $0.id == archive.id }) else { return }
        archives[index].password = password
    }

    private func simulate(_ name: String, message: LocalizedStringResource, _ state: AppState) async {
        await state.log.record(.archives, name, isSimulation: true) { await $0.write(String(localized: message)) }
        state.alert = AlertContent(title: "Simulation", message: message)
    }

    private func unlocking<Output>(
        _ name: String, _ password: String?, _ operation: (String?) async throws -> Output
    ) async throws -> (Output, String?) {
        var password = password
        while true {
            do {
                return (try await operation(password), password)
            } catch let error as ArchiveError where [.passwordRequired, .wrongPassword].contains(error) {
                try Task.checkCancellation()
                guard let answer = await askPassword(for: name, isRetry: error == .wrongPassword) else { throw CancellationError() }
                password = answer
            }
        }
    }

    private func askPassword(for name: String, isRetry: Bool) async -> String? {
        await withCheckedContinuation { passwordRequest = PasswordRequest(name: name, isRetry: isRetry, continuation: $0) }
    }

    private func work(
        _ title: LocalizedStringResource, _ state: AppState, _ operation: @escaping @MainActor (WorkProgress) async throws -> ArchiveResult?
    ) async {
        guard !isWorking else { return }
        let progress = WorkProgress()
        activity = Activity(title: title, progress: progress) { [weak self] in self?.stop() }
        let work = BackgroundWork(page: .section(.archives), progress: progress)
        state.begin(work)
        var toast: Toast?
        let task = Task {
            guard let result = try? await operation(progress) else { return }
            self.result = result
            toast = Toast(message: result.message, isProblem: !result.problems.isEmpty, problems: result.problems)
        }
        self.task = task
        await task.value
        self.task = nil
        activity = nil
        state.end(work, with: toast)
        let urls = waitingURLs
        waitingURLs = []
        if !urls.isEmpty { await open(urls, state) }
    }

    private static func distinctArchives(_ urls: [URL]) -> [URL] {
        var seen: Set<URL> = []
        return urls.filter { seen.insert(ArchiveFile($0).url).inserted }
    }
}
