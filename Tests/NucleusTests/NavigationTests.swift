import AppKit
@testable import Nucleus
import Testing

@MainActor
@Suite struct NavigationTests {
    private static let ungrouped: [AppSection] = [.overview, .settings, .help, .about]

    @Test func everySectionAppearsOnceInTheSidebar() {
        let sections = Self.ungrouped + AppSectionGroup.allCases.flatMap(\.sections)
        #expect(sections.count == AppSection.allCases.count)
        #expect(Set(sections) == Set(AppSection.allCases))
        #expect(AppSection.allCases.filter { !$0.canBeHidden } == Self.ungrouped)
    }

    @Test(arguments: AppSection.allCases)
    func everySectionHasAnExistingSymbol(section: AppSection) {
        #expect(NSImage(systemSymbolName: section.symbol, accessibilityDescription: nil) != nil)
    }

    @Test func goesBackAndForward() {
        var history = NavigationHistory()
        let pages: [AppPage] = [.section(.overview), .storage(.summary), .network(.dns)]
        pages.forEach { history.visit($0) }
        #expect(history.goBack { _ in true } == pages[1])
        #expect(history.goBack { _ in true } == pages[0])
        #expect(!history.canGoBack { _ in true })
        #expect(history.goForward { _ in true } == pages[1])
        history.visit(.section(.keys))
        #expect(!history.canGoForward { _ in true })
    }

    @Test func skipsHiddenPages() {
        var history = NavigationHistory()
        let pages: [AppPage] = [.section(.overview), .section(.containers), .network(.dns)]
        pages.forEach { history.visit($0) }
        #expect(history.goBack { $0.section != .containers } == pages[0])
    }

    @Test func opensEveryPage() throws {
        let fixture = try Fixture()
        let pages: [AppPage] = StorageTab.allCases.map(AppPage.storage) + BackupsTab.allCases.map(AppPage.backups)
            + NetworkTab.allCases.map(AppPage.network) + ExtensionsTab.allCases.map(AppPage.extensions) + PackageTab.allCases.map(AppPage.packages)
            + ServicesTab.allCases.map(AppPage.services) + EnvironmentTab.allCases.map(AppPage.environment) + KeysTab.allCases.map(AppPage.keys)
            + ActivityTab.allCases.map(AppPage.activity) + SettingsTab.allCases.map(AppPage.settings) + HelpTab.allCases.map(AppPage.help)
        for page in pages {
            fixture.state.show(page)
            #expect(fixture.state.page == page)
        }
    }
}
