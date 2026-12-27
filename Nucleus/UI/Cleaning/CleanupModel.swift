import NucleusCore
import Observation
import SwiftUI

protocol CleanupItem: Identifiable, Sendable where ID == String {
    var file: CleanableFile { get }
    var measuredSize: Int64? { get }
    var isLocked: Bool { get }
}

extension ArtifactItem: CleanupItem {
    var measuredSize: Int64? { size }
}

extension OrphanItem: CleanupItem {
    var measuredSize: Int64? { size }
    var isLocked: Bool { false }
}

extension DeveloperCacheItem: CleanupItem {
    var measuredSize: Int64? { size }
    var isLocked: Bool { false }
}

extension ProjectArtifactItem: CleanupItem {
    var measuredSize: Int64? { size }
    var isLocked: Bool { false }
}

extension CacheItem: CleanupItem {
    var measuredSize: Int64? { size }
    var isLocked: Bool { false }
}

extension LargeFile: CleanupItem {
    var measuredSize: Int64? { size }
    var isLocked: Bool { false }
}

extension FontItem: CleanupItem {
    var measuredSize: Int64? { size }
    var isLocked: Bool { false }
}

extension ToolchainVersion: CleanupItem {
    var measuredSize: Int64? { size }
    var isLocked: Bool { lock != nil }
}

extension AIModel: CleanupItem {
    var measuredSize: Int64? { size }
    var isLocked: Bool { isManagedByOllama }
}

extension DuplicateFile: CleanupItem {
    var measuredSize: Int64? { size }
    var isLocked: Bool { isOriginal }
}

@MainActor
@Observable
final class CleanupModel<Item: CleanupItem> {
    private(set) var items: [Item] = []
    private(set) var selection: Set<String> = []
    private(set) var progress: WorkProgress?
    private(set) var hasScanned = false
    @ObservationIgnored private let page: AppPage?
    @ObservationIgnored private var task: Task<[Item], Never>?
    @ObservationIgnored private var found: [Item] = []
    @ObservationIgnored private var isIncluded: (Item) -> Bool = { _ in true }

    init(page: AppPage? = nil) {
        self.page = page
    }

    var isScanning: Bool { progress != nil }

    var selectedFiles: [CleanableFile] {
        SafeCleanerService.removingNested(items.filter { selection.contains($0.id) && !$0.isLocked }.map(\.file))
    }

    var selectedSize: Int64 {
        let paths = Set(selectedFiles.map(\.url.path))
        return items.filter { paths.contains($0.id) }.compactMap(\.measuredSize).reduce(0, +)
    }

    func scan(
        _ state: AppState, preselecting isPreselected: (Item) -> Bool = { _ in false },
        _ operation: @escaping @MainActor (WorkProgress) async -> [Item]
    ) async {
        guard !isScanning else { return }
        let progress = WorkProgress()
        self.progress = progress
        let task = Task { await operation(progress) }
        self.task = task
        let work = page.map { BackgroundWork(page: $0, progress: progress) }
        if let work { state.begin(work) }
        defer { if let work { state.end(work) } }
        let results = await task.value
        guard !task.isCancelled else { return }
        self.progress = nil
        found = results
        items = results.filter(isIncluded)
        selection = Set(items.filter { !$0.isLocked && isPreselected($0) }.map(\.id))
        hasScanned = true
    }

    func cancel() {
        task?.cancel()
        progress = nil
    }

    func filter(_ isIncluded: @escaping (Item) -> Bool) {
        self.isIncluded = isIncluded
        items = found.filter(isIncluded)
        selection.formIntersection(items.map(\.id))
    }

    func update(_ transform: (Item) -> Item) {
        found = found.map(transform)
        filter(isIncluded)
        selection.subtract(items.filter(\.isLocked).map(\.id))
    }

    func binding(for item: Item) -> Binding<Bool> {
        Binding { self.selection.contains(item.id) } set: { self.setSelected($0, item) }
    }

    func setSelected(_ isSelected: Bool, _ item: Item) {
        guard !item.isLocked else { return }
        if isSelected { selection.insert(item.id) } else { selection.remove(item.id) }
    }

    func apply(_ outcomes: [CleaningOutcome]) {
        let removed = outcomes.filter { $0.result == .trashed || $0.result == .alreadyRemoved }.map(\.url.path)
        found.removeAll { item in removed.contains { item.id == $0 || FileInspector.isPath(item.id, inside: $0) } }
        filter(isIncluded)
    }
}
