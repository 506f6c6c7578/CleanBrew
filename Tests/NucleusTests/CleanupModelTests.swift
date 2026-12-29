import Foundation
@testable import Nucleus
@testable import NucleusCore
import Testing
import TestSupport

@MainActor
@Suite struct CleanupModelTests {
    private let fixture: Fixture
    private let model = CleanupModel<LargeFile>()
    private let files: [LargeFile]

    init() throws {
        fixture = try Fixture()
        files = try fixture.makeFiles(["Downloads/film.mov": 2_000_000_000, "Downloads/installateur.dmg": 300_000_000, "Movies/clip.mov": 120_000_000])
    }

    private func scan(preselecting isPreselected: (LargeFile) -> Bool = { _ in false }) async {
        let files = files
        await model.scan(fixture.state, preselecting: isPreselected) { _ in files }
    }

    private func names(_ items: [LargeFile]) -> [String] { items.map(\.file.url.lastPathComponent) }

    @Test func selectsNothingByDefault() async {
        await scan()
        #expect(model.items == files)
        #expect(model.selectedFiles.isEmpty)
    }

    @Test func filtersByTextSizeAndCategory() async {
        await scan()
        model.filter.search = "DOWNLOADS"
        #expect(names(model.visibleItems) == ["film.mov", "installateur.dmg"])
        model.filter.category = LargeFile.Kind.video.rawValue
        #expect(names(model.visibleItems) == ["film.mov"])
        model.clearFilter()
        model.filter.minimumSize = 500_000_000
        #expect(names(model.visibleItems) == ["film.mov"])
        #expect(model.items.count == 3)
    }

    @Test func offersOnlyUsefulSizes() {
        #expect(CleanupFilter.usefulSizes(for: [120_000_000, 300_000_000, 2_000_000_000]) == [500_000_000, 1_000_000_000])
        #expect(CleanupFilter.usefulSizes(for: [120_000_000, 120_000_000]).isEmpty)
        #expect(CleanupFilter.usefulSizes(for: []).isEmpty)
    }

    @Test func neverCleansAHiddenSelection() async throws {
        await scan { _ in true }
        model.filter.search = "clip"
        #expect(model.selectedFiles.map(\.url.lastPathComponent) == ["clip.mov"])
        #expect(model.hiddenSelectionCount == 2)
        #expect(Array(model.selectedSizes.values) == [120_000_000])
        let outcomes = try #require(await fixture.state.clean(model.selectedFiles, sizes: model.selectedSizes, origin: "Test"))
        model.apply(outcomes)
        #expect(outcomes.map(\.result) == [.trashed])
        model.clearFilter()
        #expect(names(model.items) == ["film.mov", "installateur.dmg"])
        #expect(names(model.items).allSatisfy { FileInspector.exists(fixture.sandbox.layout.home.appending(path: "Downloads/\($0)").path) })
    }

    @Test func keepsAGroupOfDuplicatesWhole() async throws {
        let items = try fixture.makeFiles(["Documents/original.pdf": 10, "Desktop/copie.pdf": 10, "Desktop/autre.pdf": 10]).map { file in
            let name = file.file.url.lastPathComponent
            return DuplicateFile(
                file: file.file, group: name == "autre.pdf" ? "2" : "1", size: file.size, creationDate: nil,
                stamp: DuplicateFile.Stamp(fingerprint: file.file.fingerprint, size: 10, modification: .now), isOriginal: name == "original.pdf"
            )
        }
        let model = CleanupModel<DuplicateFile>()
        await model.scan(fixture.state) { _ in items }
        model.filter.search = "copie"
        #expect(Set(model.visibleItems.map(\.file.url.lastPathComponent)) == ["copie.pdf", "original.pdf"])
        for item in model.visibleItems { model.setSelected(true, item) }
        #expect(model.selectedFiles.map(\.url.lastPathComponent) == ["copie.pdf"])
    }

    @Test func forgetsAFilterThatNoLongerApplies() async {
        await scan()
        model.filter.category = LargeFile.Kind.installer.rawValue
        model.apply([CleaningOutcome(url: files[1].file.url, result: .trashed)])
        #expect(!model.filter.isActive)
        #expect(names(model.visibleItems) == ["film.mov", "clip.mov"])
    }
}
