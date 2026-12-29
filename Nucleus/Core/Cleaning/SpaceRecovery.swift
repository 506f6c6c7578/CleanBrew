import Foundation

package struct SpaceRecovery: Hashable, Sendable {
    package struct Balance: Hashable, Sendable {
        package let estimated: Int64
        package let inTrash: Int64
        package let freed: Int64

        package var emptied: Int64 { estimated - inTrash }
        package var isLowerThanExpected: Bool { emptied > 0 && Double(freed) < Double(emptied) * SpaceRecovery.expectedFraction }
    }

    private static let expectedFraction = 0.9

    private let sizes: [JournalEntry.ID: Int64]
    private let freeBefore: Int64

    package init?(outcomes: [CleaningOutcome], sizes: [String: Int64], entries: [JournalEntry], freeBefore: Int64) {
        let removed = Set(outcomes.filter { $0.result == .trashed }.map(\.url.path))
        let latest = Dictionary(entries.filter { removed.contains($0.sourcePath) }.map { ($0.sourcePath, $0.id) }) { first, _ in first }
        self.init(sizes: Dictionary(uniqueKeysWithValues: latest.compactMap { path, id in sizes[path].map { (id, $0) } }), freeBefore: freeBefore)
    }

    private init?(sizes: [JournalEntry.ID: Int64], freeBefore: Int64) {
        guard !sizes.isEmpty else { return nil }
        self.sizes = sizes
        self.freeBefore = freeBefore
    }

    package func merging(_ next: SpaceRecovery) -> SpaceRecovery {
        SpaceRecovery(sizes: sizes.merging(next.sizes) { $1 }, freeBefore: freeBefore) ?? next
    }

    package func balance(entries: [JournalEntry], free: Int64) -> Balance {
        let statuses = Dictionary(entries.filter { sizes[$0.id] != nil }.map { ($0.id, $0.current.status) }) { first, _ in first }
        func total(_ isIncluded: (JournalEntry.Status?) -> Bool) -> Int64 {
            sizes.reduce(0) { $0 + (isIncluded(statuses[$1.key]) ? $1.value : 0) }
        }
        return Balance(estimated: total { $0 != .restored }, inTrash: total { $0 == .trashed }, freed: max(0, free - freeBefore))
    }
}
