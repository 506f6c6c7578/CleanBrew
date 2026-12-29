import Foundation
@testable import NucleusCore
import Testing

@Suite struct ReviewMemoryTests {
    private func crashes(_ names: String..., severity: ReviewFinding.Severity = .attention) throws -> ReviewFinding {
        try #require(ReviewFinding(.crashes, severity, "Applications qui plantent", items: names.map { .init(id: $0, name: $0) }))
    }

    private func review(_ findings: [ReviewFinding], unread: [ReviewFinding.Subject] = []) -> Review {
        Review(date: .now, findings: findings, capacity: nil, battery: nil, protections: [], unread: unread)
    }

    @Test func hidesAnIgnoredFinding() throws {
        var memory = ReviewMemory()
        let finding = try crashes("Acme")
        #expect(memory.split([finding]).new == [finding])
        memory.add(finding)
        #expect(memory.split([finding]).new.isEmpty)
        #expect(memory.split([finding]).known == [finding])
        memory.remove(.crashes)
        #expect(memory.isEmpty)
    }

    @Test func bringsBackOnlyTheNewItems() throws {
        var memory = ReviewMemory()
        memory.add(try crashes("Acme"))
        let findings = memory.split([try crashes("Acme", "Studio")])
        #expect(findings.new.map { $0.items.map(\.name) } == [["Studio"]])
        #expect(findings.known.map { $0.items.map(\.name) } == [["Acme"]])
    }

    @Test func bringsBackAFindingThatGotWorse() throws {
        var memory = ReviewMemory()
        memory.add(try crashes("Acme", severity: .attention))
        #expect(memory.split([try crashes("Acme", severity: .critical)]).new.count == 1)
        #expect(memory.split([try crashes("Acme", severity: .information)]).new.isEmpty)
    }

    @Test func distinguishesTheProtections() {
        var memory = ReviewMemory()
        let findings = ReviewService.protectionFindings([ProtectionService.diskEncryption("FileVault is Off."), ProtectionService.firewall("(State = 0)")])
        memory.add(findings[0])
        #expect(memory.split(findings).new == [findings[1]])
    }

    @Test func forgetsWhatIsSolvedButNotWhatIsUnread() throws {
        var memory = ReviewMemory()
        let finding = try crashes("Acme")
        memory.add(finding)
        #expect(memory.updated(with: review([])).isEmpty)
        #expect(memory.updated(with: review([], unread: [.crashes])).split([finding]).new.isEmpty)
    }

    @Test func survivesARelaunchAndDamagedData() throws {
        var memory = ReviewMemory()
        memory.add(try crashes("Acme"))
        #expect(ReviewMemory(data: memory.data) == memory)
        #expect(ReviewMemory(data: Data("{".utf8)).isEmpty)
        #expect(ReviewMemory(data: nil).isEmpty)
    }
}
