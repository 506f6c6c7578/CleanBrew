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

    @Test func namesWhatCouldNotBeRead() {
        let checks = [ProtectionService.firewall("(State = 1)"), ProtectionCheck.unknown(.backup)]
        #expect(ReviewService.unread(checks, hasReadCertificates: true) == [.protection(.backup)])
        #expect(ReviewService.unread(checks, hasReadCertificates: false) == [.protection(.backup), .certificates])
        #expect(ReviewService.unread([], hasReadCertificates: true).isEmpty)
    }

    @Test func leavesNamesOutOfTheReport() throws {
        let review = Review(
            date: .now,
            findings: [try #require(ReviewFinding(.certificates, .attention, "Certificats bientôt expirés", items: [.init(id: "1", name: "Alex Martin")]))],
            capacity: VolumeCapacity(total: 1000, available: 100, purgeable: 0),
            battery: nil,
            protections: [ProtectionCheck(.backup, .safe, "Time Machine sauvegarde sur Disque d'Alex.")],
            unread: [.protection(.firewall)]
        )
        var record = LogRecord(id: UUID(), date: .now, source: .application, category: .cleaning, subject: "/Users/alex/secret", isSimulation: true)
        record.entries = [LogRecord.Entry(date: .now, line: LogLine(.removed, "/Users/alex/secret"))]
        record.status = .succeeded
        let machine = MachineInfo(processor: "Apple M4", memory: 1 << 34, systemVersion: "27.0")
        let text = DiagnosticReport(version: "1.0", machine: machine, hasFullDiskAccess: false, review: review, records: [record]).text
        for expected in ["Nucleus 1.0", "macOS 27.0", "Certificats bientôt expirés", "Coupe-feu"] { #expect(text.contains(expected)) }
        for secret in ["Alex", "alex", "secret"] { #expect(!text.contains(secret)) }
    }

    @Test func limitsTheOperationsOfTheReport() {
        let review = Review(date: .now, findings: [], capacity: nil, battery: nil, protections: [], unread: [])
        let records = (0 ..< 30).map { _ in
            LogRecord(id: UUID(), date: .now, source: .terminal, category: .hosts, subject: "", isSimulation: false)
        }
        let machine = MachineInfo(processor: "", memory: 0, systemVersion: "")
        let text = DiagnosticReport(version: nil, machine: machine, hasFullDiskAccess: true, review: review, records: records).text
        #expect(text.split(separator: "\n").count { $0.contains(String(localized: LogCategory.hosts.title)) } == 20)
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
