import NucleusCore
import Observation

@MainActor
@Observable
final class OrphansModel {
    let cleanup = CleanupModel<OrphanItem>()

    func scan(_ state: AppState) async {
        cleanup.outcomes = []
        await state.refresh()
        await cleanup.scan { await state.orphanDetector.scan(brew: state.inventory, index: state.catalog.index) }
    }

    func clean(_ state: AppState) async {
        await state.refresh()
        let current = await state.orphanDetector.scan(brew: state.inventory, index: state.catalog.index)
        let stillOrphaned = Set(current.map(\.file))
        let files = cleanup.selectedFiles
        let refused = files.filter { !stillOrphaned.contains($0) && FileInspector.exists($0.url.path) }.map {
            CleaningOutcome(url: $0.url, result: .refused("N'est plus considéré comme orphelin"))
        }
        guard let outcomes = await state.clean(files.filter(stillOrphaned.contains), origin: "Orphelins") else { return }
        cleanup.apply(outcomes + refused)
    }
}

@MainActor
@Observable
final class CachesModel {
    let cleanup = CleanupModel<CacheItem>()

    func scan(_ state: AppState) async {
        cleanup.outcomes = []
        await state.refresh()
        await cleanup.scan { await CacheInventory(safety: state.safety).scan(brew: state.inventory, index: state.catalog.index) }
    }

    func clean(_ state: AppState) async {
        let selected = Set(cleanup.selectedFiles)
        let refused = cleanup.items.filter { selected.contains($0.file) }.compactMap { item in
            item.users.first(where: state.runtime.isRunning).map { app in
                CleaningOutcome(url: item.file.url, result: .refused("\(app.displayName) est ouverte"))
            }
        }
        let refusedURLs = Set(refused.map(\.url))
        let files = selected.filter { !refusedURLs.contains($0.url) }
        guard let outcomes = await state.clean(Array(files), origin: "Caches") else { return }
        cleanup.apply(outcomes + refused)
    }
}

@MainActor
@Observable
final class DeveloperCachesModel {
    let cleanup = CleanupModel<DeveloperCacheItem>()

    func scan(_ state: AppState) async {
        cleanup.outcomes = []
        await cleanup.scan { await DeveloperCacheInventory(safety: state.safety).scan() }
    }

    func clean(_ state: AppState) async {
        guard let outcomes = await state.clean(cleanup.selectedFiles, origin: "Caches de développement") else { return }
        cleanup.apply(outcomes)
    }
}

@MainActor
@Observable
final class ProjectArtifactsModel {
    let cleanup = CleanupModel<ProjectArtifactItem>()
    private(set) var unreadableFolders: [String] = []

    func scan(_ state: AppState) async {
        cleanup.outcomes = []
        let inventory = ProjectArtifactInventory(safety: state.safety)
        await cleanup.scan { await inventory.scan() }
        unreadableFolders = inventory.unreadableFolders()
    }

    func clean(_ state: AppState) async {
        let files = cleanup.selectedFiles
        let tracked = await ProjectArtifactInventory(safety: state.safety).trackedFiles(among: files)
        let refused = tracked.map { CleaningOutcome(url: $0.url, result: .refused("Ce dossier est suivi par Git")) }
        guard let outcomes = await state.clean(files.filter { !tracked.contains($0) }, origin: "Dépendances de projets")
        else { return }
        cleanup.apply(outcomes + refused)
    }
}

@MainActor
@Observable
final class LaunchItemsModel {
    private(set) var items: [LaunchItem] = []
    private(set) var isLoading = false
    private(set) var pendingID: LaunchItem.ID?

    func load(_ state: AppState) async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        await state.loadIfNeeded()
        items = await state.launchItems.items(safety: state.safety, index: state.catalog.index)
    }

    func setEnabled(_ isEnabled: Bool, _ item: LaunchItem, _ state: AppState) async {
        await perform(on: item, state) { try await state.launchItems.setEnabled(isEnabled, for: item) }
    }

    func remove(_ item: LaunchItem, _ state: AppState) async {
        await perform(on: item, state) {
            let failures = state.settings.isDryRun ? [] : await state.launchItems.unload([item.file], layout: .system)
            let outcomes = failures.isEmpty
                ? await state.clean([item.file], origin: item.ownerName ?? item.label) ?? []
                : failures
            if let problem = outcomes.compactMap(\.problem).first {
                state.alert = AlertContent(title: "Suppression impossible", message: problem)
            }
        }
    }

    private func perform(on item: LaunchItem, _ state: AppState, _ operation: () async throws -> Void) async {
        guard pendingID == nil else { return }
        pendingID = item.id
        defer { pendingID = nil }
        do { try await operation() } catch { state.report(error) }
        await load(state)
    }
}
