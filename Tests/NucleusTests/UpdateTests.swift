import Foundation
@testable import Nucleus
import Testing

@MainActor
@Suite struct UpdateTests {
    private let fixture: Fixture

    init() throws { fixture = try Fixture() }

    private func launch(_ version: String?) -> Bool { UpdateController(defaults: fixture.defaults, version: version).recordLaunch() }

    @Test func opensTheReleaseNotesOnceAfterAnUpdate() {
        #expect(!launch("2.9.0"))
        #expect(!launch("2.9.0"))
        #expect(launch("2.10.0"))
        #expect(!launch("2.10.0"))
    }

    @Test func staysQuietAfterGoingBackToAnOlderVersion() {
        #expect(!launch("2.10.0"))
        #expect(!launch("2.9.0"))
        #expect(!launch(nil))
    }

    @Test func recognizesAnUpdateFromAVersionThatRecordedNothing() {
        fixture.defaults.set(Date.now, forKey: "SULastCheckTime")
        #expect(launch("2.9.0"))
        #expect(!launch("2.9.0"))
    }

    @Test func waitsForTheInterfaceBeforeOpeningTheReleaseNotes() async {
        var openings = 0
        fixture.state.openReleaseNotes()
        await fixture.state.activate {} showReleaseNotes: { openings += 1 }
        #expect(openings == 1)
        fixture.state.openReleaseNotes()
        #expect(openings == 2)
    }
}
