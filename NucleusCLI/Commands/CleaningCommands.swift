import Foundation
import NucleusCore

struct CleaningCommands {
    let context: Context
    let invocation: Invocation

    func clean() async throws {
        let inventory = try await context.inventory()
        let catalog = await context.catalog(inventory)
        let (applicationCaches, developerCaches) = await context.caches(inventory, catalog)
        let caches = applicationCaches.filter { !$0.users.isEmpty }
        let refused = caches.compactMap { $0.refusal(runtime: context.runtime) }
        let refusedURLs = Set(refused.map(\.url))
        let available = caches.filter { !refusedURLs.contains($0.file.url) }.map { ($0.file, $0.size) }
        let sizes = Dictionary((available + developerCaches.map { ($0.file, $0.size) }).map { ($0.0.url.path, $0) }) { first, _ in first }
        let files = SafeCleanerService.removingNested(sizes.values.map(\.0)).sorted { size(of: $0, sizes) > size(of: $1, sizes) }
        for file in files { Terminal.printColumns(Terminal.size(size(of: file, sizes)), file.url.path) }
        for outcome in refused { Terminal.printColumns(String(localized: "ignoré"), outcome.url.path, outcome.problem ?? "") }

        let total = files.reduce(0) { $0 + size(of: $1, sizes) }
        guard try authorize(files.count, total: total) else { return }
        let outcomes = try await clean(files, origin: String(localized: "Caches"), refused: refused)
        try report(outcomes, sizes: sizes.mapValues(\.1))
    }

    func uninstall() async throws {
        let inventory = try await context.inventory()
        let catalog = await context.catalog(inventory)
        let app = try catalog.application(named: invocation.name).identity
        let progress = WorkProgress()
        let artifacts = await Terminal.tracking(progress) {
            await context.scanner.scan(app, brew: inventory, index: catalog.index, progress: progress)
        }
        let selected = artifacts.filter(\.isSelectedByDefault)
        Terminal.printColumns("app", app.bundleURL.path)
        for item in artifacts {
            let isSelected = item.isSelectedByDefault
            Terminal.printColumns(isSelected ? item.confidence.percentage : String(localized: "conservé"), item.url.path, String(localized: item.evidence.explanation))
        }
        let cask = inventory.cask(providing: app)
        if let cask { print(String(localized: "Homebrew supprimera définitivement l'application, installée par le cask \(cask.token). Ses résidus iront dans la Corbeille.")) }
        if context.runtime.isRunning(app) { print(String(localized: "\(app.displayName) est ouverte et sera d'abord quittée.")) }

        let total = selected.compactMap(\.size).reduce(FileInspector.size(of: app.bundleURL) ?? 0, +)
        guard try authorize(selected.count + 1, total: total) else { return }
        let outcomes = try await context.record(.uninstall, app.displayName, invocation) { log in
            try await context.uninstaller.uninstall(
                UninstallRequest(app: app, cask: cask, files: selected.map(\.file)),
                safety: context.safety,
                options: CleaningOptions(dryRun: isSimulation),
                log: log
            ) { print($0) }
        }
        try report(outcomes)
    }

    func duplicates() async throws {
        guard !invocation.operands.isEmpty else { throw InvocationError.missingFolder }
        let finder = DuplicateFinder(safety: context.safety)
        let folder = try finder.validate(folder: URL(filePath: invocation.name))
        let progress = WorkProgress()
        let files = await Terminal.tracking(progress) { await finder.scan([folder], progress: progress) }
        for file in files {
            Terminal.printColumns(file.isOriginal ? String(localized: "conservé") : String(localized: "copie"), Terminal.size(file.size), file.file.url.path)
        }
        let copies = files.filter { !$0.isOriginal }
        guard try authorize(copies.count, total: copies.reduce(0) { $0 + $1.size }) else { return }
        let refused = DuplicateFinder.refused(copies, among: files)
        let refusedURLs = Set(refused.map(\.url))
        let outcomes = try await clean(copies.map(\.file).filter { !refusedURLs.contains($0.url) }, origin: String(localized: "Doublons"), refused: refused)
        try report(outcomes + refused, sizes: Dictionary(copies.map { ($0.id, $0.size) }) { first, _ in first })
    }

    private var isSimulation: Bool { context.isSimulation(invocation) }

    private func clean(_ files: [CleanableFile], origin: String, refused: [CleaningOutcome]) async throws -> [CleaningOutcome] {
        let progress = WorkProgress()
        return try await context.record(.cleaning, origin, invocation) { log in
            await log.write(refused)
            return try await Terminal.tracking(progress) {
                try await context.cleaner.clean(
                    files, origin: origin, safety: context.safety, dryRun: isSimulation, progress: progress, log: log
                )
            }
        }
    }

    private func size(of file: CleanableFile, _ sizes: [String: (CleanableFile, Int64)]) -> Int64 {
        sizes[file.url.path]?.1 ?? 0
    }

    private func authorize(_ count: Int, total: Int64) throws -> Bool {
        guard count > 0 else {
            print(String(localized: "Rien à supprimer."))
            return false
        }
        return try context.authorize(invocation, String(localized: "Supprimer \(count) éléments, \(Terminal.size(total)) ?"))
    }

    private func report(_ outcomes: [CleaningOutcome], sizes: [String: Int64] = [:]) throws {
        let problems = outcomes.filter { $0.problem != nil }
        for outcome in problems { Terminal.printError("\(outcome.url.path) : \(outcome.problem ?? "")") }
        let count = outcomes.count { $0.result == .trashed || $0.result == .simulated }
        print(
            isSimulation
                ? String(localized: "Simulation : \(count) éléments seraient supprimés, rien n'a été modifié.")
                : String(localized: "\(count) éléments supprimés.")
        )
        let trashed = outcomes.filter { $0.result == .trashed }.compactMap { sizes[$0.url.path] }.reduce(0, +)
        if trashed > 0 { print(String(localized: "Environ \(Terminal.size(trashed)) dans la Corbeille : l'espace sera libéré quand vous la viderez.")) }
        if !problems.isEmpty { throw ExitCode.failure }
    }
}
