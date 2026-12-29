import Foundation
@testable import Nucleus
@testable import NucleusCore
import Testing

@MainActor
@Suite struct SettingsStoreTests {
    private let fixture: Fixture

    init() throws { fixture = try Fixture() }

    private var relaunched: SettingsStore { SettingsStore(defaults: fixture.defaults) }

    @Test func keepsTheChoicesAfterARelaunch() {
        let settings = fixture.state.settings
        settings.reviewSchedule = .weekly
        settings.setVisible(false, .containers)
        settings.setExpanded(false, .developer)
        #expect(relaunched.reviewSchedule == .weekly)
        #expect(relaunched.hiddenSections == [.containers])
        #expect(relaunched.collapsedGroups == [.developer])
    }

    @Test func neverHidesTheEssentialSections() {
        fixture.state.settings.setVisible(false, .settings)
        #expect(fixture.state.settings.isVisible(.settings))
        fixture.defaults.set(["help", "inconnue", "hosts"], forKey: "hiddenSections")
        #expect(relaunched.hiddenSections == [.hosts])
    }

    @Test func ignoresAndRestoresAFinding() throws {
        let finding = try #require(ReviewFinding(.crashes, .attention, "Test", items: [.init(id: "Acme", name: "Acme")]))
        fixture.state.settings.ignore(finding)
        #expect(relaunched.ignoredFindings.split([finding]).new.isEmpty)
        fixture.state.settings.stopIgnoring(.crashes)
        #expect(relaunched.ignoredFindings.split([finding]).new == [finding])
    }

    @Test func ignoresAProtectionEverywhere() throws {
        let check = ProtectionService.firewall("(State = 0)")
        let finding = try #require(ReviewService.protectionFindings([check]).first)
        fixture.state.settings.ignore(finding)
        #expect(fixture.state.settings.ignoredFindings.covers(check))
        fixture.state.settings.stopIgnoring(.protection(.firewall))
        #expect(!fixture.state.settings.ignoredFindings.covers(check))
        #expect(!fixture.state.settings.ignoredFindings.covers(ProtectionService.firewall("(State = 1)")))
    }

    @Test func remembersTheLastReview() {
        let review = Review(date: Date(timeIntervalSinceReferenceDate: 1000), findings: [], capacity: nil, battery: nil, protections: [], unread: [])
        #expect(relaunched.seenFindings == nil)
        fixture.state.settings.remember(review)
        #expect(relaunched.lastReview == review.date)
        #expect(relaunched.seenFindings != nil)
    }
}
