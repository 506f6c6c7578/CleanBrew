import Foundation
import NucleusCore

struct CleaningCommands {
    let context: Context
    let invocation: Invocation

    func clean() async throws {
        let inventory = try await context.inventory()
        let catalog = await context.catalog(inventory)
        async let applicationCaches = CacheInventory(safety: context.safety).scan(brew: inventory, index: catalog.index)
        async let developerCaches = DeveloperCacheInventory(safety: context.safety).scan()
        let caches = await applicationCaches.filter { !$0.users.isEmpty }
        let refused = caches.compactMap { $0.refusal(runtime: context.runtime) }
        let refusedURLs = Set(refused.map(\.url))
        let available = caches.filter { !refusedURLs.contains($0.file.url) }.map { ($0.file, $0.size) }
        let sizes = await Dictionary((available + developerCaches.map { ($0.file, $0.size) }).map { ($0.0.url.path, $0) }) { first, _ in first }
        let files = SafeCleanerService.removingNested(sizes.values.map(\.0)).sorted { size(of: $0, sizes) > size(of: $1, sizes) }
        for file in files { Terminal.printColumns(Terminal.size(size(of: file, sizes)), file.url.path) }
        for outcome in refused { Terminal.printColumns(String(localized: "ignoré"), outcome.url.path, outcome.problem ?? "") }

        let total = files.reduce(0) { $0 + size(of: $1, sizes) }
        guard try authorize(files.count, total: total) else { return }
        let outcomes = try await context.cleaner.clean(files, origin: String(localized: "Caches"), safety: context.safety, dryRun: isSimulation)
        try report(outcomes)
    }

    func uninstall() async throws {
        let inventory = try await context.inventory()
        let catalog = await context.catalog(inventory)
        let app = try catalog.application(named: invocation.name).identity
        let artifacts = await context.scanner.scan(app, brew: inventory, index: catalog.index)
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
        let outcomes = try await context.uninstaller.uninstall(
            UninstallRequest(app: app, cask: cask, files: selected.map(\.file)),
            safety: context.safety,
            options: CleaningOptions(dryRun: isSimulation)
        ) { print($0) }
        try report(outcomes)
    }

    private var isSimulation: Bool { invocation.isDryRun || context.preferences.isDryRun }

    private func size(of file: CleanableFile, _ sizes: [String: (CleanableFile, Int64)]) -> Int64 {
        sizes[file.url.path]?.1 ?? 0
    }

    private func authorize(_ count: Int, total: Int64) throws -> Bool {
        guard count > 0 else {
            print(String(localized: "Rien à supprimer."))
            return false
        }
        if isSimulation || invocation.isConfirmed { return true }
        guard Terminal.isInteractive else { throw InvocationError.confirmationRequired }
        guard Terminal.confirm(String(localized: "Supprimer \(count) éléments, \(Terminal.size(total)) ?")) else {
            print(String(localized: "Annulé."))
            return false
        }
        return true
    }

    private func report(_ outcomes: [CleaningOutcome]) throws {
        let problems = outcomes.filter { $0.problem != nil }
        for outcome in problems { Terminal.printError("\(outcome.url.path) : \(outcome.problem ?? "")") }
        let count = outcomes.count { $0.result == .trashed || $0.result == .simulated }
        print(
            isSimulation
                ? String(localized: "Simulation : \(count) éléments seraient supprimés, rien n'a été modifié.")
                : String(localized: "\(count) éléments supprimés.")
        )
        if !problems.isEmpty { throw ExitCode.failure }
    }
}
