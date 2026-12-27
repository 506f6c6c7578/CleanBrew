import Foundation
import NucleusCore

enum ExitCode: Error {
    case failure
}

struct RecordedError: LocalizedError {
    let error: any Error

    var errorDescription: String? { error.localizedDescription }
}

struct Context {
    static let log = ActivityLog(source: .terminal)

    let preferences = StoredPreferences()
    let runtime = SystemApplicationRuntime()
    let hasFullDiskAccess = PermissionManager().hasFullDiskAccess()
    let brew: HomebrewService
    let safety: SafetyGuard
    let cleaner: SafeCleanerService
    let uninstaller: UninstallService
    let launchItems = LaunchItemService()
    let configuration = ConfigurationService()

    init() {
        let journal = OperationJournal(fileURL: OperationJournal.defaultURL())
        brew = HomebrewService(askpass: Bundle.main.url(forResource: "askpass", withExtension: "sh"))
        safety = SafetyGuard(exclusions: preferences.exclusions)
        cleaner = SafeCleanerService(trash: SystemTrash(), journal: journal)
        uninstaller = UninstallService(
            brew: brew, cleaner: cleaner, journal: journal, launchItems: launchItems, runtime: runtime
        )
    }

    var scanner: ArtifactScanner { ArtifactScanner(safety: safety, runtime: runtime, hasFullDiskAccess: hasFullDiskAccess) }
    var orphanDetector: OrphanDetector { OrphanDetector(safety: safety, runtime: runtime, hasFullDiskAccess: hasFullDiskAccess) }

    func isSimulation(_ invocation: Invocation) -> Bool { invocation.isDryRun || preferences.isDryRun }

    func authorize(_ invocation: Invocation, _ question: String) throws -> Bool {
        if isSimulation(invocation) || invocation.isConfirmed { return true }
        guard Terminal.isInteractive else { throw InvocationError.confirmationRequired }
        guard Terminal.confirm(question) else {
            print(String(localized: "Annulé."))
            return false
        }
        return true
    }

    func record<Output>(
        _ category: LogCategory, _ subject: String, _ invocation: Invocation, _ operation: (LogOperation) async throws -> Output
    ) async throws -> Output {
        do {
            return try await Self.log.record(category, subject, isSimulation: isSimulation(invocation), operation)
        } catch {
            throw RecordedError(error: error)
        }
    }

    func inventory() async throws -> BrewInventory {
        brew.executable == nil ? .empty : try await brew.inventory()
    }

    func catalog(_ inventory: BrewInventory) async -> AppCatalog {
        await AppDiscoveryService().catalog(brew: inventory)
    }

    func caches(_ inventory: BrewInventory, _ catalog: AppCatalog) async -> ([CacheItem], [DeveloperCacheItem]) {
        let applicationProgress = WorkProgress()
        let developerProgress = WorkProgress()
        return await Terminal.tracking(applicationProgress, developerProgress) {
            async let applications = CacheInventory(safety: safety).scan(brew: inventory, index: catalog.index, progress: applicationProgress)
            async let developer = DeveloperCacheInventory(safety: safety).scan(progress: developerProgress)
            return await (applications, developer)
        }
    }
}

extension AppCatalog {
    func application(named name: String) throws -> InstalledApp {
        guard !name.isEmpty else { throw InvocationError.missingName }
        let matches = applications.filter {
            [$0.identity.displayName, $0.identity.bundleIdentifier].contains { $0.caseInsensitiveCompare(name) == .orderedSame }
        }
        guard let app = matches.first else { throw InvocationError.unknownApplication(name) }
        guard matches.count == 1 else {
            throw InvocationError.ambiguousApplication(name, matches.map(\.identity.bundleIdentifier))
        }
        return app
    }
}
