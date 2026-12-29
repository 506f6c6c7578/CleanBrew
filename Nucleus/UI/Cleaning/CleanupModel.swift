import NucleusCore
import Observation
import SwiftUI

protocol CleanupItem: Identifiable, Sendable where ID == String {
    var file: CleanableFile { get }
    var measuredSize: Int64? { get }
    var isLocked: Bool { get }
    var category: CleanupCategory? { get }
    var searchTerms: [String] { get }
    var linkedGroup: String? { get }
}

extension CleanupItem {
    var isLocked: Bool { false }
    var category: CleanupCategory? { nil }
    var searchTerms: [String] { [] }
    var linkedGroup: String? { nil }
}

extension ArtifactItem: CleanupItem {
    var measuredSize: Int64? { size }
}

extension OrphanItem: CleanupItem {
    var measuredSize: Int64? { size }
    var category: CleanupCategory? { CleanupCategory(id: locationName, title: locationName) }
}

extension DeveloperCacheItem: CleanupItem {
    var measuredSize: Int64? { size }
    var searchTerms: [String] { [String(localized: cache.title)] }
}

extension ProjectArtifactItem: CleanupItem {
    var measuredSize: Int64? { size }
    var category: CleanupCategory? { CleanupCategory(id: artifact.rawValue, title: String(localized: artifact.title)) }
    var searchTerms: [String] { [projectName] }
}

extension CacheItem: CleanupItem {
    var measuredSize: Int64? { size }
    var searchTerms: [String] { users.map(\.displayName) }
}

extension LargeFile: CleanupItem {
    var measuredSize: Int64? { size }
    var category: CleanupCategory? { CleanupCategory(id: kind.rawValue, title: String(localized: kind.title)) }
}

extension FontItem: CleanupItem {
    var measuredSize: Int64? { size }
    var searchTerms: [String] { [familyName] + postScriptNames }
    var category: CleanupCategory? {
        duplicates.isEmpty
            ? CleanupCategory(id: "unique", title: String(localized: "Un seul exemplaire"))
            : CleanupCategory(id: "duplicate", title: String(localized: "Présentes en double"))
    }
}

extension ToolchainVersion: CleanupItem {
    var measuredSize: Int64? { size }
    var isLocked: Bool { lock != nil }
    var category: CleanupCategory? { CleanupCategory(id: toolchain.rawValue, title: toolchain.title) }
    var searchTerms: [String] { ["\(toolchain.title) \(name)", toolchain.manager] }
}

extension AIModel: CleanupItem {
    var measuredSize: Int64? { size }
    var isLocked: Bool { isManagedByOllama }
    var category: CleanupCategory? { CleanupCategory(id: library.rawValue, title: library.title) }
    var searchTerms: [String] { [name] }
}

extension DuplicateFile: CleanupItem {
    var measuredSize: Int64? { size }
    var isLocked: Bool { isOriginal }
    var linkedGroup: String? { group }
    var category: CleanupCategory? {
        let folder = file.url.path.dropFirst(URL.homeDirectory.path.count).split(separator: "/").first.map(String.init)
        return folder.map { CleanupCategory(id: $0, title: FileManager.default.displayName(atPath: URL.homeDirectory.appending(path: $0).path)) }
    }
}

@MainActor
@Observable
final class CleanupModel<Item: CleanupItem> {
    private(set) var items: [Item] = []
    private(set) var visibleItems: [Item] = []
    private(set) var categories: [CleanupCategory] = []
    private(set) var sizeFilters: [Int64] = []
    private(set) var selection: Set<String> = []
    private(set) var progress: WorkProgress?
    private(set) var hasScanned = false
    var filter = CleanupFilter() { didSet { if filter != oldValue { applyFilter() } } }
    @ObservationIgnored private let page: AppPage?
    @ObservationIgnored private var task: Task<[Item], Never>?

    init(page: AppPage? = nil) {
        self.page = page
    }

    var isScanning: Bool { progress != nil }

    var selectedFiles: [CleanableFile] {
        SafeCleanerService.removingNested(visibleItems.filter { selection.contains($0.id) && !$0.isLocked }.map(\.file))
    }

    var selectedSizes: [String: Int64] {
        let paths = Set(selectedFiles.map(\.url.path))
        return Dictionary(visibleItems.filter { paths.contains($0.id) }.map { ($0.id, $0.measuredSize ?? 0) }) { first, _ in first }
    }

    var hiddenSelectionCount: Int {
        filter.isActive ? selection.subtracting(visibleItems.map(\.id)).count : 0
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
        let results = await task.value
        if let work { state.end(work, with: task.isCancelled ? nil : work.scanResult()) }
        guard !task.isCancelled else { return }
        self.progress = nil
        setItems(results)
        selection = Set(results.filter { !$0.isLocked && isPreselected($0) }.map(\.id))
        hasScanned = true
    }

    func cancel() {
        task?.cancel()
        progress = nil
    }

    func clearFilter() {
        filter = CleanupFilter()
    }

    func update(_ transform: (Item) -> Item) {
        setItems(items.map(transform))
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
        setItems(items.filter { item in !removed.contains { item.id == $0 || FileInspector.isPath(item.id, inside: $0) } })
        selection.formIntersection(items.map(\.id))
    }

    private func setItems(_ items: [Item]) {
        self.items = items
        categories = Set(items.compactMap(\.category)).sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        sizeFilters = CleanupFilter.usefulSizes(for: items.compactMap(\.measuredSize))
        if let category = filter.category, !categories.contains(where: { $0.id == category }) { filter.category = nil }
        if filter.minimumSize > 0, !sizeFilters.contains(filter.minimumSize) { filter.minimumSize = 0 }
        applyFilter()
    }

    private func applyFilter() {
        guard filter.isActive else { return visibleItems = items }
        let matches = items.filter(filter.matches)
        let groups = Set(matches.compactMap(\.linkedGroup))
        let paths = Set(matches.map(\.id))
        visibleItems = items.filter { item in paths.contains(item.id) || item.linkedGroup.map(groups.contains) == true }
    }
}
