import NucleusCore
import Observation

@MainActor
@Observable
final class OrphansModel {
    let cleanup = CleanupModel<OrphanItem>()

    func scan(_ state: AppState) async {
        cleanup.outcomes = []
        await cleanup.scan { progress in
            await state.refresh()
            return await state.orphanDetector.scan(brew: state.inventory, index: state.catalog.index, progress: progress)
        }
    }

    func clean(_ state: AppState) async {
        await state.refresh()
        let current = await state.orphanDetector.scan(brew: state.inventory, index: state.catalog.index)
        let stillOrphaned = Set(current.map(\.file))
        let files = cleanup.selectedFiles
        let refused = files.filter { !stillOrphaned.contains($0) && FileInspector.exists($0.url.path) }.map {
            CleaningOutcome(url: $0.url, result: .refused(String(localized: "N'est plus considéré comme orphelin")))
        }
        guard let outcomes = await state.clean(files.filter(stillOrphaned.contains), origin: String(localized: "Orphelins"), refused: refused) else { return }
        cleanup.apply(outcomes)
    }
}

@MainActor
@Observable
final class CachesModel {
    let cleanup = CleanupModel<CacheItem>()

    func scan(_ state: AppState) async {
        cleanup.outcomes = []
        await cleanup.scan { progress in
            await state.refresh()
            return await CacheInventory(safety: state.safety).scan(brew: state.inventory, index: state.catalog.index, progress: progress)
        }
    }

    func clean(_ state: AppState) async {
        let selected = Set(cleanup.selectedFiles)
        let refused = cleanup.items.filter { selected.contains($0.file) }.compactMap { $0.refusal(runtime: state.runtime) }
        let refusedURLs = Set(refused.map(\.url))
        let files = selected.filter { !refusedURLs.contains($0.url) }
        guard let outcomes = await state.clean(Array(files), origin: String(localized: "Caches"), refused: refused) else { return }
        cleanup.apply(outcomes)
    }
}

@MainActor
@Observable
final class DeveloperCachesModel {
    let cleanup = CleanupModel<DeveloperCacheItem>()

    func scan(_ state: AppState) async {
        cleanup.outcomes = []
        await cleanup.scan { await DeveloperCacheInventory(safety: state.safety).scan(progress: $0) }
    }

    func clean(_ state: AppState) async {
        guard let outcomes = await state.clean(cleanup.selectedFiles, origin: String(localized: "Caches de développement")) else { return }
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
        await cleanup.scan { await inventory.scan(progress: $0) }
        unreadableFolders = inventory.unreadableFolders()
    }

    func clean(_ state: AppState) async {
        let files = cleanup.selectedFiles
        let tracked = await ProjectArtifactInventory(safety: state.safety).trackedFiles(among: files)
        let refused = tracked.map { CleaningOutcome(url: $0.url, result: .refused(String(localized: "Ce dossier est suivi par Git"))) }
        guard let outcomes = await state.clean(files.filter { !tracked.contains($0) }, origin: String(localized: "Dépendances de projets"), refused: refused)
        else { return }
        cleanup.apply(outcomes)
    }
}

@MainActor
@Observable
final class LargeFilesModel {
    let cleanup = CleanupModel<LargeFile>()
    private(set) var unreadableFolders: [String] = []
    var kind: LargeFile.Kind? { didSet { applyFilter() } }
    var minimumSize = LargeFileInventory.minimumSize { didSet { applyFilter() } }

    func scan(_ state: AppState) async {
        cleanup.outcomes = []
        let inventory = LargeFileInventory(safety: state.safety)
        await cleanup.scan { await inventory.scan(progress: $0) }
        unreadableFolders = inventory.unreadableFolders()
    }

    func clean(_ state: AppState) async {
        guard let outcomes = await state.clean(cleanup.selectedFiles, origin: String(localized: "Gros fichiers")) else { return }
        cleanup.apply(outcomes)
    }

    private func applyFilter() {
        cleanup.filter { [kind, minimumSize] item in
            item.size >= minimumSize && (kind == nil || item.kind == kind)
        }
    }
}

@MainActor
@Observable
final class FontsModel {
    let cleanup = CleanupModel<FontItem>()

    func scan(_ state: AppState) async {
        cleanup.outcomes = []
        await cleanup.scan { await FontInventory(safety: state.safety).scan(progress: $0) }
    }

    func clean(_ state: AppState) async {
        guard let outcomes = await state.clean(cleanup.selectedFiles, origin: String(localized: "Polices")) else { return }
        if state.settings.isDryRun {
            cleanup.apply(outcomes)
        } else {
            await scan(state)
            cleanup.outcomes = outcomes
        }
    }
}

@MainActor
@Observable
final class ToolchainsModel {
    let cleanup = CleanupModel<ToolchainVersion>()

    func scan(_ state: AppState) async {
        cleanup.outcomes = []
        await cleanup.scan { await ToolchainInventory(safety: state.safety).scan(progress: $0) }
    }

    func clean(_ state: AppState) async {
        let files = cleanup.selectedFiles
        let locked = Set(await ToolchainInventory(safety: state.safety).scan().filter { $0.lock != nil }.map(\.file))
        let refused = files.filter(locked.contains).map {
            CleaningOutcome(url: $0.url, result: .refused(String(localized: "Cette version sert maintenant")))
        }
        guard let outcomes = await state.clean(files.filter { !locked.contains($0) }, origin: String(localized: "Node et Python"), refused: refused) else { return }
        cleanup.apply(outcomes)
    }
}

@MainActor
@Observable
final class SimulatorsModel {
    private(set) var inventory = SimulatorInventory.empty
    private(set) var isLoading = false

    func load(_ state: AppState) async {
        guard let service = state.simulators, !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            inventory = try await service.inventory()
        } catch is CancellationError {
            return
        } catch {
            state.report(error, title: "Simulateurs indisponibles")
        }
    }

    func delete(_ runtime: SimulatorRuntime, _ state: AppState) async {
        await delete(named: runtime.name, state) { try await $0.delete(runtime) }
    }

    func delete(_ devices: [SimulatorDevice], _ state: AppState) async {
        await delete(named: devices.map(\.name).joined(separator: ", "), state) { try await $0.delete(devices) }
    }

    private func delete(named name: String, _ state: AppState, _ operation: (SimulatorService) async throws -> Void) async {
        guard let service = state.simulators else { return }
        await state.performOrSimulate(
            .simulators, name,
            title: "Suppression du simulateur...",
            simulation: "Suppression définitive prévue : \(name)."
        ) { try await operation(service) }
        await load(state)
    }
}

@MainActor
@Observable
final class SnapshotsModel {
    private(set) var snapshots: [TimeMachineSnapshot] = []
    private(set) var capacity: VolumeCapacity?
    private(set) var isLoading = false

    private let service = TimeMachineSnapshotService()

    func load(_ state: AppState) async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            snapshots = try await service.snapshots()
            capacity = await Self.readCapacity()
        } catch is CancellationError {
            return
        } catch {
            state.report(error, title: "Instantanés indisponibles")
        }
    }

    func delete(_ snapshots: [TimeMachineSnapshot], _ state: AppState) async {
        await state.performOrSimulate(
            .snapshots, snapshots.map(\.id).joined(separator: ", "),
            title: "Suppression des instantanés...",
            simulation: "Suppression définitive prévue : \(snapshots.count) instantanés."
        ) { try await service.delete(snapshots) }
        await load(state)
    }

    private nonisolated static func readCapacity() async -> VolumeCapacity? { .current() }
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
        await perform(on: item, state) {
            await state.track(.launchItems, item.label) { log in
                await log.write(isEnabled ? String(localized: "Activé") : String(localized: "Désactivé"))
                try await state.launchItems.setEnabled(isEnabled, for: item)
            }
        }
    }

    func remove(_ item: LaunchItem, _ state: AppState) async {
        await perform(on: item, state) {
            let failures = state.settings.isDryRun ? [] : await state.launchItems.unload([item.file], layout: .system)
            let files = failures.isEmpty ? [item.file] : []
            let outcomes = await state.clean(files, origin: item.ownerName ?? item.label, refused: failures) ?? []
            if let problem = outcomes.compactMap(\.problem).first {
                state.alert = AlertContent(title: "Suppression impossible", reason: problem)
            }
        }
    }

    private func perform(on item: LaunchItem, _ state: AppState, _ operation: () async -> Void) async {
        guard pendingID == nil else { return }
        pendingID = item.id
        defer { pendingID = nil }
        await operation()
        await load(state)
    }
}
