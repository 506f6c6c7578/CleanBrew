import Foundation
@testable import NucleusCore
import Testing

@Suite struct ReviewTests {
    private func package(_ name: String, latest: String = "2") -> BrewPackage {
        BrewPackage(kind: .formula, token: name, name: name, installedVersion: "1", latestVersion: latest, isOutdated: latest != "1")
    }

    @Test func keepsOnlyProtectionsThatNeedAttention() {
        let checks = [
            ProtectionService.diskEncryption("FileVault is Off."),
            ProtectionService.firewall("(State = 0)"),
            ProtectionService.applicationControl("assessments enabled"),
            ProtectionCheck.unknown(.backup),
        ]
        let findings = ReviewService.protectionFindings(checks)
        #expect(findings.map(\.subject) == [.protection(.diskEncryption), .protection(.firewall)])
        #expect(findings.map(\.severity) == [.critical, .attention])
    }

    @Test func warnsAboutLowDiskSpace() {
        let full = VolumeCapacity(total: 1000, available: 99, purgeable: 0)
        let roomy = VolumeCapacity(total: 1000, available: 100, purgeable: 0)
        #expect(ReviewService.statusFindings(full, nil).map(\.subject) == [.diskSpace])
        #expect(ReviewService.statusFindings(roomy, nil).isEmpty)
        #expect(ReviewService.statusFindings(nil, nil).isEmpty)
    }

    @Test func warnsAboutAWornBattery() throws {
        func battery(_ capacity: Int) -> BatteryStatus? {
            BatteryStatus(properties: ["DesignCapacity": 1000, "AppleRawMaxCapacity": capacity, "CurrentCapacity": 50, "CycleCount": 10])
        }
        #expect(try ReviewService.statusFindings(nil, #require(battery(790))).map(\.subject) == [.battery])
        #expect(try ReviewService.statusFindings(nil, #require(battery(800))).isEmpty)
    }

    @Test func summarisesLongLists() throws {
        #expect(ReviewService.packageFindings(.empty).isEmpty)
        let five = try #require(ReviewService.packageFindings(BrewInventory(formulae: (1 ... 5).map { package("p\($0)") }, casks: [])).first)
        #expect(five.detail.contains("p5"))
        let six = try #require(ReviewService.packageFindings(BrewInventory(formulae: (1 ... 6).map { package("p\($0)") }, casks: [])).first)
        #expect(six.detail.contains("p4") && !six.detail.contains("p5"))
        #expect(six.severity == .information)
    }
}
