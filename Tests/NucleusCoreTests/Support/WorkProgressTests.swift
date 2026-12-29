import Foundation
@testable import NucleusCore
import Testing
import TestSupport

@Suite struct WorkProgressTests {
    private let sandbox: Sandbox

    init() throws { sandbox = try Sandbox() }

    @Test func boundsTheFraction() {
        let progress = WorkProgress()
        #expect(progress.snapshot.fraction == nil)
        progress.start(.bytes, total: 200)
        progress.advance(by: 50)
        #expect(progress.snapshot.fraction == 0.25)
        progress.advance(by: 500)
        #expect(progress.snapshot.fraction == 1)
        progress.start(.items, total: 0)
        #expect(progress.snapshot.fraction == nil)
        #expect(progress.snapshot.completed == 0)
    }

    @Test func countsEveryConcurrentItem() async {
        let progress = WorkProgress()
        let results: [Int] = await Array(0 ..< 500).concurrentCompactMap(progress: progress) { $0.isMultiple(of: 2) ? $0 : nil }
        #expect(results.count == 250)
        #expect(progress.snapshot.completed == 500)
        #expect(progress.snapshot.fraction == 1)
    }

    @Test func countsEveryMeasuredEntry() async throws {
        let home = sandbox.layout.home
        for index in 0 ..< 30 { try sandbox.makeFile(home.appending(path: "mesure/a/b/c/d/\(index)")) }
        let progress = WorkProgress()
        _ = try await DiskScanner(layout: sandbox.layout).scan(home.appending(path: "mesure"), progress: progress)
        #expect(progress.snapshot.completed == 34)
        #expect(progress.snapshot.fraction == nil)
        let known = WorkProgress()
        _ = try await DiskScanner(layout: sandbox.layout).scan(home, progress: known)
        #expect(known.snapshot.fraction != nil)
    }

    @Test func readsEveryComparedByte() async throws {
        let content = Data(repeating: 7, count: 50000)
        for name in ["a", "b", "c"] { try sandbox.makeFile(sandbox.layout.home.appending(path: "Documents/\(name).bin"), contents: content) }
        let finder = DuplicateFinder(safety: SafetyGuard(layout: sandbox.layout), minimumSize: 1000)
        let progress = WorkProgress()
        #expect(await finder.scan(finder.defaultFolders, progress: progress).count == 3)
        #expect(progress.snapshot.unit == .bytes)
        #expect(progress.snapshot.completed == 150_000)
        #expect(progress.snapshot.fraction == 1)
    }
}
