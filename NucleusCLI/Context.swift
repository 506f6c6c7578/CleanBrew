import Foundation
import NucleusCore

enum ExitCode: Error {
    case failure
}

struct Context {
    let preferences = StoredPreferences()
    let runtime = SystemApplicationRuntime()
    let hasFullDiskAccess = PermissionManager().hasFullDiskAccess()
    let brew: HomebrewService
    let safety: SafetyGuard
    let cleaner: SafeCleanerService
    let uninstaller: UninstallService

    init() {
        let askpass = Bundle.main.executableURL?.resolvingSymlinksInPath()
            .deletingLastPathComponent().deletingLastPathComponent().appending(path: "Resources/askpass.sh")
        let journal = OperationJournal(fileURL: OperationJournal.defaultURL())
        brew = HomebrewService(askpass: askpass.flatMap { FileInspector.exists($0.path) ? $0 : nil })
        safety = SafetyGuard(exclusions: preferences.exclusions)
        cleaner = SafeCleanerService(trash: SystemTrash(), journal: journal)
        uninstaller = UninstallService(
            brew: brew, cleaner: cleaner, journal: journal, launchItems: LaunchItemService(), runtime: runtime
        )
    }

    var scanner: ArtifactScanner { ArtifactScanner(safety: safety, runtime: runtime, hasFullDiskAccess: hasFullDiskAccess) }
    var orphanDetector: OrphanDetector { OrphanDetector(safety: safety, runtime: runtime, hasFullDiskAccess: hasFullDiskAccess) }

    func inventory() async throws -> BrewInventory {
        brew.executable == nil ? .empty : try await brew.inventory()
    }

    func catalog(_ inventory: BrewInventory) async -> AppCatalog {
        await AppDiscoveryService().catalog(brew: inventory)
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
