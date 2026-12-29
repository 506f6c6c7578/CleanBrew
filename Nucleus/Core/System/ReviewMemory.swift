import Foundation

package struct ReviewMemory: Codable, Hashable, Sendable {
    private struct Entry: Codable, Hashable {
        var severity: ReviewFinding.Severity
        var items: Set<String>
    }

    private var entries: [String: Entry] = [:]

    package init() {}

    package init(data: Data?) {
        self = data.flatMap { try? JSONDecoder().decode(Self.self, from: $0) } ?? Self()
    }

    package var data: Data? { try? JSONEncoder().encode(self) }
    package var isEmpty: Bool { entries.isEmpty }

    package mutating func add(_ finding: ReviewFinding) {
        let known = entries[finding.subject.key]
        entries[finding.subject.key] = Entry(severity: finding.severity, items: (known?.items ?? []).union(finding.items.map(\.id)))
    }

    package mutating func remove(_ subject: ReviewFinding.Subject) {
        entries[subject.key] = nil
    }

    package func updated(with review: Review) -> ReviewMemory {
        var memory = ReviewMemory()
        for subject in review.unread { memory.entries[subject.key] = entries[subject.key] }
        review.findings.forEach { memory.add($0) }
        return memory
    }

    package func covers(_ check: ProtectionCheck) -> Bool {
        check.finding.map { split([$0]).new.isEmpty } ?? false
    }

    package func split(_ findings: [ReviewFinding]) -> (new: [ReviewFinding], known: [ReviewFinding]) {
        (findings.compactMap { part(of: $0, isKnown: false) }, findings.compactMap { part(of: $0, isKnown: true) })
    }

    private func part(of finding: ReviewFinding, isKnown: Bool) -> ReviewFinding? {
        guard let entry = entries[finding.subject.key], finding.severity >= entry.severity else { return isKnown ? nil : finding }
        guard !finding.items.isEmpty else { return isKnown ? finding : nil }
        return finding.keeping { entry.items.contains($0.id) == isKnown }
    }
}
