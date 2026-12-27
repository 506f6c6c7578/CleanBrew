import Foundation

package struct UninstallRequest: Sendable {
    package let app: AppIdentity
    package let cask: BrewPackage?
    package let files: [CleanableFile]
    package let isApplicationRemoved: Bool

    package init(app: AppIdentity, cask: BrewPackage?, files: [CleanableFile], isApplicationRemoved: Bool = false) {
        self.app = app
        self.cask = cask
        self.files = files
        self.isApplicationRemoved = isApplicationRemoved
    }
}

package struct CleaningOptions: Sendable {
    package let dryRun: Bool
    package let usesHomebrewZap: Bool

    package init(dryRun: Bool, usesHomebrewZap: Bool = false) {
        self.dryRun = dryRun
        self.usesHomebrewZap = usesHomebrewZap
    }
}

package enum UninstallError: DescribedError, Equatable, Sendable {
    case stillRunning(String)
    case stillInstalled(String)
    case replaced(String)
    case applicationNotRemoved(String)

    package var message: LocalizedStringResource {
        switch self {
        case let .stillRunning(name): "\(name) est encore ouverte : quittez-la puis réessayez"
        case let .stillInstalled(name): "\(name) est de nouveau installée : ses fichiers sont conservés"
        case let .replaced(name): "\(name) a changé depuis l'analyse : relancez-la"
        case let .applicationNotRemoved(reason): "L'application n'a pas été supprimée, ses fichiers sont conservés : \(reason)"
        }
    }
}

package struct UninstallService: Sendable {
    private let brew: HomebrewService
    private let cleaner: SafeCleanerService
    private let journal: OperationJournal
    private let launchItems: LaunchItemService
    private let runtime: any ApplicationRuntime

    package init(
        brew: HomebrewService,
        cleaner: SafeCleanerService,
        journal: OperationJournal,
        launchItems: LaunchItemService,
        runtime: any ApplicationRuntime
    ) {
        self.brew = brew
        self.cleaner = cleaner
        self.journal = journal
        self.launchItems = launchItems
        self.runtime = runtime
    }

    package func uninstall(
        _ request: UninstallRequest,
        safety: SafetyGuard,
        options: CleaningOptions,
        log: LogOperation? = nil,
        onLine: @Sendable (String) async -> Void
    ) async throws -> [CleaningOutcome] {
        let application = try await prepareApplication(request, safety: safety, dryRun: options.dryRun)
        if !options.dryRun { try await journal.ensureWritable() }
        let removal = try await removeApplication(application, request: request, safety: safety, options: options, log: log, onLine: onLine)
        let failures = options.dryRun ? [] : await launchItems.unload(
            request.files.filter { (try? safety.validate($0)) != nil },
            layout: safety.layout
        )
        await log?.write(failures)
        let keptURLs = Set(failures.map(\.url))
        let residuals = try await cleaner.clean(
            request.files.filter { !keptURLs.contains($0.url) },
            origin: request.app.displayName,
            safety: safety,
            dryRun: options.dryRun,
            log: log
        )
        return removal + failures + residuals
    }

    private func prepareApplication(_ request: UninstallRequest, safety: SafetyGuard, dryRun: Bool) async throws -> CleanableFile? {
        let app = request.app
        if request.isApplicationRemoved {
            guard !FileInspector.exists(app.bundleURL.path),
                  runtime.installedLocations(ofIdentifier: app.bundleIdentifier).isEmpty
            else { throw UninstallError.stillInstalled(app.displayName) }
            return nil
        }
        let file = try safety.cleanableFile(at: app.bundleURL, scope: .application)
        guard BundleReader.bundleIdentifier(at: app.bundleURL) == app.bundleIdentifier else {
            throw UninstallError.replaced(app.displayName)
        }
        if !dryRun, runtime.isRunning(app), await !runtime.quit(app) {
            throw UninstallError.stillRunning(app.displayName)
        }
        return file
    }

    private func removeApplication(
        _ application: CleanableFile?,
        request: UninstallRequest,
        safety: SafetyGuard,
        options: CleaningOptions,
        log: LogOperation?,
        onLine: @Sendable (String) async -> Void
    ) async throws -> [CleaningOutcome] {
        if let cask = request.cask {
            let outcomes = try await uninstallCask(cask, application: application, request: request, options: options) { line in
                await log?.write(line)
                await onLine(line)
            }
            await log?.write(outcomes)
            return outcomes
        }
        guard let application else { return [] }
        let outcomes = try await cleaner.clean(
            [application],
            origin: request.app.displayName,
            safety: safety,
            dryRun: options.dryRun,
            log: log
        )
        if let problem = outcomes.compactMap(\.problem).first { throw UninstallError.applicationNotRemoved(problem) }
        return outcomes
    }

    private func uninstallCask(
        _ cask: BrewPackage,
        application: CleanableFile?,
        request: UninstallRequest,
        options: CleaningOptions,
        onLine: @Sendable (String) async -> Void
    ) async throws -> [CleaningOutcome] {
        let action = BrewAction.uninstall(cask, zap: options.usesHomebrewZap, force: application == nil)
        try await brew.perform(action, dryRun: options.dryRun, onLine: onLine)
        let url = request.app.bundleURL
        guard !options.dryRun else { return [CleaningOutcome(url: url, result: .simulated)] }
        guard !FileInspector.exists(url.path) else {
            throw UninstallError.applicationNotRemoved(String(localized: "Homebrew a laissé l'application en place"))
        }
        try await journal.append(JournalEntry(
            origin: request.app.displayName,
            sourcePath: url.path,
            scope: .application,
            detail: "brew install --cask \(cask.token)",
            status: .uninstalledByHomebrew
        ))
        return [CleaningOutcome(url: url, result: .trashed)]
    }
}
