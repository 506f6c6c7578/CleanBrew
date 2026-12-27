import NucleusCore
import Observation

@MainActor
@Observable
final class ResidualsModel {
    let app: InstalledApp
    let isApplicationRemoved: Bool
    let cleanup = CleanupModel<ArtifactItem>()
    private(set) var completion: UninstallCompletion?

    @ObservationIgnored private unowned let state: AppState

    init(app: InstalledApp, isApplicationRemoved: Bool, state: AppState) {
        self.app = app
        self.isApplicationRemoved = isApplicationRemoved
        self.state = state
    }

    var cask: BrewPackage? { state.inventory.cask(providing: app.identity) }

    func scan() async {
        await cleanup.scan(state, preselecting: \.isSelectedByDefault) { [state, app] progress in
            await state.artifactScanner.scan(app.identity, brew: state.inventory, index: state.catalog.index, progress: progress)
        }
    }

    func uninstall() async {
        let request = UninstallRequest(
            app: app.identity,
            cask: cask,
            files: cleanup.selectedFiles,
            isApplicationRemoved: isApplicationRemoved
        )
        let isSimulation = state.settings.isDryRun
        let sizes = Dictionary(cleanup.items.map { ($0.id, $0.size) }) { first, _ in first }
        let applicationSize = state.applications.first { $0.id == app.id }?.size
        guard let outcomes = await state.uninstall(request) else { return }
        cleanup.apply(outcomes)
        guard !isSimulation else { return state.showToast(for: outcomes) }
        let removedPaths = outcomes.filter { $0.result == .trashed }.map(\.url.path)
        completion = UninstallCompletion(
            appName: app.identity.displayName,
            isResidualOnly: isApplicationRemoved,
            isManagedByHomebrew: request.cask != nil,
            outcomes: outcomes,
            removedSize: removedPaths.compactMap { $0 == app.id ? applicationSize : sizes[$0] ?? nil }.reduce(0, +)
        )
        if isApplicationRemoved, outcomes.problems.isEmpty { state.acknowledgeRemoval(of: app) }
    }
}
