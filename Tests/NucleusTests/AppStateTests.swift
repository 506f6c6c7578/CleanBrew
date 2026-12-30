import AppKit
@testable import Nucleus
@testable import NucleusCore
import Testing
import TestSupport

@MainActor
@Suite struct AppStateTests {
    private func finding(_ subject: ReviewFinding.Subject, _ severity: ReviewFinding.Severity, _ names: String...) throws -> ReviewFinding {
        try #require(ReviewFinding(subject, severity, "Test", items: names.map { .init(id: $0, name: $0) }))
    }

    @Test func simulationLeavesFilesInPlace() async throws {
        let fixture = try Fixture(isDryRun: true)
        let file = try #require(try fixture.makeFiles(["Downloads/film.mov": 100]).first)
        let outcomes = await fixture.state.clean([file.file], sizes: [file.id: 100], origin: "Test")
        #expect(outcomes?.map(\.result) == [.simulated])
        #expect(FileInspector.exists(file.id))
        #expect(fixture.state.recovery == nil)
    }

    @Test func remembersWhatWentToTheTrash() async throws {
        let fixture = try Fixture()
        let file = try #require(try fixture.makeFiles(["Downloads/film.mov": 100]).first)
        await fixture.state.clean([file.file], sizes: [file.id: 100], origin: "Test")
        #expect(!FileInspector.exists(file.id))
        let balance = try #require(await fixture.state.recoveryBalance())
        #expect(balance.estimated == 100)
        #expect(balance.inTrash == 100)
        #expect(fixture.state.toasts.count == 1)
        fixture.state.forgetRecovery()
        #expect(await fixture.state.recoveryBalance() == nil)
    }

    @Test func refusesAnExcludedFolder() async throws {
        let fixture = try Fixture()
        let file = try #require(try fixture.makeFiles(["Downloads/film.mov": 100]).first)
        #expect(fixture.state.settings.addExclusion(fixture.sandbox.layout.home.appending(path: "Downloads").path))
        let outcomes = await fixture.state.clean([file.file], origin: "Test")
        #expect(outcomes?.first?.problem != nil)
        #expect(FileInspector.exists(file.id))
    }

    @Test func announcesAScanThatEndsOnAnotherPage() async throws {
        let state = try Fixture().state
        let model = ScanModel<Int>(page: .section(.crashes))
        state.section = .crashes
        await model.scan(state) { _ in
            state.section = .hosts
            #expect(state.hiddenWork.count == 1)
            return 1
        }
        #expect(state.hiddenWork.isEmpty)
        let toast = try #require(state.toasts.first)
        #expect(!toast.isProblem)
        state.open(toast)
        #expect(state.section == .crashes)
        #expect(state.toasts.isEmpty)
    }

    @Test func staysQuietWhenTheResultIsOnScreen() async throws {
        let state = try Fixture().state
        state.section = .crashes
        await ScanModel<Int>(page: .section(.crashes)).scan(state) { _ in 1 }
        state.show(StorageTab.summary)
        await CleanupModel<LargeFile>(page: .storage(.largeFiles)).scan(state) { _ in [] }
        #expect(state.toasts.isEmpty)
    }

    @Test func staysQuietWhenAScanIsCancelled() async throws {
        let state = try Fixture().state
        state.section = .hosts
        let model = CleanupModel<LargeFile>(page: .storage(.largeFiles))
        await model.scan(state) { _ in
            model.cancel()
            return []
        }
        #expect(state.toasts.isEmpty)
        #expect(state.backgroundWork.isEmpty)
    }

    @Test func announcesTheSameScanOnlyOnce() async throws {
        let state = try Fixture().state
        state.section = .hosts
        let model = ScanModel<Int>(page: .section(.crashes))
        for _ in 0 ..< 2 { await model.scan(state) { _ in 1 } }
        #expect(state.toasts.count == 1)
        await model.scan(state) { _ in throw CocoaError(.fileReadNoPermission) }
        #expect(state.toasts.map(\.isProblem) == [false, true])
    }

    @Test func notifiesOnlyAboutNewImportantFindings() throws {
        let known = try finding(.crashes, .attention, "Acme")
        var seen = ReviewMemory()
        seen.add(known)
        let findings = [try finding(.crashes, .attention, "Acme", "Studio"), try finding(.packages, .information, "wget")]
        #expect(AppState.unseen(findings, since: nil).isEmpty)
        #expect(AppState.unseen(findings, since: seen).map { $0.items.map(\.name) } == [["Studio"]])
        #expect(AppState.unseen([known], since: seen).isEmpty)
    }

    @Test func waitsForTheChosenPeriod() {
        let now = Date.now
        #expect(PeriodicTask.isDue(since: nil, every: 60, now: now))
        #expect(PeriodicTask.isDue(since: now.addingTimeInterval(-60), every: 60, now: now))
        #expect(!PeriodicTask.isDue(since: now.addingTimeInterval(-59), every: 60, now: now))
        #expect(ReviewSchedule.never.period == nil)
    }

    @Test func doesNotReviewWhenNothingIsScheduled() async throws {
        let fixture = try Fixture()
        await fixture.state.reviewOnSchedule()
        #expect(fixture.state.overview.value == nil)
    }

    @Test func explainsAnApplicationThatCannotBeUninstalled() async throws {
        let fixture = try Fixture()
        await fixture.state.uninstallApplication(at: fixture.sandbox.layout.home.appending(path: "Absente.app"))
        #expect(fixture.state.section == .uninstaller)
        #expect(fixture.state.target == nil)
        #expect(fixture.state.alert != nil)
    }

    @Test func opensTheUninstallerFromTheFinderWithoutDeleting() async throws {
        let fixture = try Fixture()
        let app = try fixture.sandbox.makeApp("Acme", identifier: "com.example.acme")
        await fixture.state.uninstallApplication(at: app.bundleURL)
        #expect(fixture.state.target?.app.identity.bundleIdentifier == "com.example.acme")
        #expect(fixture.state.alert == nil)
        #expect(FileInspector.exists(app.bundleURL.path))
    }

    @Test func readsTheFilesSentByTheFinder() throws {
        let fixture = try Fixture()
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        #expect(ServiceProvider.files(in: pasteboard).isEmpty)
        let file = try #require(try fixture.makeFiles(["Pictures/avec espace.jpg": 1]).first).file.url
        pasteboard.writeObjects([file as NSURL, "https://exemple.fr" as NSString])
        #expect(ServiceProvider.files(in: pasteboard).map(\.path) == [file.path])
    }

    @Test func offersEveryServiceDeclaredToMacOS() throws {
        let fixture = try Fixture()
        let provider = ServiceProvider(state: fixture.state)
        let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let data = try Data(contentsOf: root.appending(path: "Nucleus/Resources/Info.plist"))
        let information = try #require(try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
        let services = try #require(information["NSServices"] as? [[String: Any]])
        #expect(services.count == 4)
        let names = services.compactMap { ($0["NSMenuItem"] as? [String: String])?["default"] }
        #expect(FinderService.allCases.allSatisfy { names.contains($0.rawValue) })
        for message in services.compactMap({ $0["NSMessage"] as? String }) {
            #expect(provider.responds(to: NSSelectorFromString("\(message):userData:error:")))
        }
    }
}
