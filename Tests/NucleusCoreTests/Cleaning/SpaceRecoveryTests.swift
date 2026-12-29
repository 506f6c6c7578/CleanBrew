import Foundation
@testable import NucleusCore
import Testing

@Suite struct SpaceRecoveryTests {
    private func entry(_ path: String, _ status: JournalEntry.Status, id: UUID = UUID()) -> JournalEntry {
        JournalEntry(id: id, origin: "Caches", sourcePath: path, scope: .libraryEntry, status: status)
    }

    private func trashed(_ path: String) -> CleaningOutcome { CleaningOutcome(url: URL(filePath: path), result: .trashed) }

    @Test func countsNothingWhileTheTrashIsFull() throws {
        let entries = [entry("/a", .trashed)]
        let recovery = try #require(SpaceRecovery(outcomes: [trashed("/a")], sizes: ["/a": 100], entries: entries, freeBefore: 1000))
        let balance = recovery.balance(entries: entries, free: 990)
        #expect([balance.estimated, balance.inTrash, balance.freed, balance.emptied] == [100, 100, 0, 0])
        #expect(!balance.isLowerThanExpected)
    }

    @Test func comparesTheResultOnceTheTrashIsEmptied() throws {
        let id = UUID()
        let recovery = try #require(
            SpaceRecovery(outcomes: [trashed("/a")], sizes: ["/a": 100], entries: [entry("/a", .trashed, id: id)], freeBefore: 1000)
        )
        let emptied = [entry("/a", .removedFromTrash, id: id)]
        #expect(!recovery.balance(entries: emptied, free: 1095).isLowerThanExpected)
        #expect(recovery.balance(entries: emptied, free: 1050).isLowerThanExpected)
        #expect(recovery.balance(entries: emptied, free: 1050).emptied == 100)
    }

    @Test func leavesRestoredFilesOut() throws {
        let id = UUID()
        let recovery = try #require(
            SpaceRecovery(outcomes: [trashed("/a")], sizes: ["/a": 100], entries: [entry("/a", .trashed, id: id)], freeBefore: 0)
        )
        #expect(recovery.balance(entries: [entry("/a", .restored, id: id)], free: 0).estimated == 0)
    }

    @Test func ignoresSimulationsAndFailures() {
        let outcomes = [CleaningOutcome(url: URL(filePath: "/a"), result: .simulated), CleaningOutcome(url: URL(filePath: "/b"), result: .failed("non"))]
        #expect(SpaceRecovery(outcomes: outcomes, sizes: ["/a": 1, "/b": 1], entries: [entry("/a", .trashed)], freeBefore: 0) == nil)
    }

    @Test func addsSeveralCleanups() throws {
        let entries = [entry("/a", .trashed), entry("/b", .trashed)]
        let first = try #require(SpaceRecovery(outcomes: [trashed("/a")], sizes: ["/a": 100], entries: entries, freeBefore: 1000))
        let second = try #require(SpaceRecovery(outcomes: [trashed("/b")], sizes: ["/b": 50], entries: entries, freeBefore: 5000))
        let balance = first.merging(second).balance(entries: entries, free: 1010)
        #expect([balance.estimated, balance.inTrash, balance.freed] == [150, 150, 10])
    }
}
