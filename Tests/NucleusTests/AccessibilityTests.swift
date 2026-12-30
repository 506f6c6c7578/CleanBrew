import AppKit
@testable import Nucleus
@testable import NucleusCore
import SwiftUI
import Testing
import TestSupport

@MainActor
@Suite(.serialized) struct AccessibilityTests {
    private let fixture: Fixture
    private let models = PageModels()

    init() throws { fixture = try Fixture() }

    private func elements(on page: AppPage) -> [AccessibleElement] {
        fixture.state.show(page)
        return AccessibleElement.all(in: SectionContent().environment(fixture.state, models))
    }

    private func controls(on page: AppPage) -> [AccessibleElement] { elements(on: page).filter(\.isControl) }

    private func expectDistinctNames(_ controls: [AccessibleElement], containing names: [String], _ location: SourceLocation = #_sourceLocation) {
        #expect(controls.allSatisfy { !$0.name.isEmpty }, sourceLocation: location)
        #expect(Set(controls.map(\.name)).count == controls.count, "\(controls.map(\.name))", sourceLocation: location)
        for name in names { #expect(controls.contains { $0.name.contains(name) }, "\(controls.map(\.name))", sourceLocation: location) }
    }

    @Test(arguments: AppSection.allCases)
    func everyControlHasAName(section: AppSection) {
        let elements = elements(on: .section(section))
        #expect(elements.count > 1)
        #expect(elements.allSatisfy { !$0.isControl || !$0.name.isEmpty }, "\(elements.filter(\.isControl))")
    }

    @Test func findingsCanBeIgnoredOneByOne() async throws {
        let findings = [
            try #require(ReviewFinding(.crashes, .attention, "Applications qui plantent", items: [.init(id: "Acme", name: "Acme")])),
            try #require(ReviewFinding(.sshKeys, .critical, "Clés à protéger", items: [.init(id: "id_rsa", name: "id_rsa")])),
        ]
        let review = Review(date: .now, findings: findings, capacity: nil, battery: nil, protections: [], unread: [])
        await fixture.state.overview.scan(fixture.state) { _ in review }
        expectDistinctNames(controls(on: .section(.overview)), containing: findings.map { "Ignorer : \($0.title)" })
        fixture.state.settings.ignore(findings[0])
        expectDistinctNames(controls(on: .section(.overview)), containing: ["Points ignorés", findings[1].title])
    }

    @Test func archiveRowsHaveNames() async throws {
        let runner = RecordingRunner { _ in CommandResult(output: Data("Path = a.txt\nSize = 1\n\nPath = b.txt\nSize = 2\n".utf8)) }
        let model = ArchivesModel(service: ArchiveService(sevenZip: URL(filePath: "/bin/ls"), runner: runner))
        let archive = try fixture.sandbox.makeFile(fixture.sandbox.layout.home.appending(path: "a.zip"))
        await model.open([archive], fixture.state)
        let controls = AccessibleElement.all(in: ArchivesView().environment(model).environment(fixture.state, models)).filter(\.isControl)
        #expect(controls.allSatisfy { !$0.name.isEmpty }, "\(controls)")
        for name in ["Vérifier", "Fermer l'archive", "Tout extraire"] { #expect(controls.contains { $0.name == name }, "\(controls.map(\.name))") }
        let sheet = AccessibleElement.all(in: ArchiveCreationView(draft: .init(sources: [archive])).environment(model).environment(fixture.state, models))
        #expect(sheet.filter(\.isControl).allSatisfy { !$0.name.isEmpty }, "\(sheet.filter(\.isControl))")
    }

    @Test func containersCanBeToldApart() async {
        let containers = ["base", "cache"].map { Container(id: $0, name: $0, image: "", state: .running, status: "", ports: "") }
        await models.containers.scan(fixture.state) { _ in [ContainerInventory(engine: .docker, containers: containers)] }
        expectDistinctNames(controls(on: .section(.containers)), containing: containers.map(\.name))
    }

    @Test func protectionsCanBeToldApart() async throws {
        let checks = [ProtectionService.diskEncryption("FileVault is Off."), ProtectionService.firewall("(State = 0)")]
        await models.protections.scan(fixture.state) { _ in checks }
        expectDistinctNames(controls(on: .section(.protection)), containing: checks.map { "Ignorer : \(String(localized: $0.kind.title))" })
        fixture.state.settings.ignore(try #require(checks[1].finding))
        let controls = controls(on: .section(.protection))
        #expect(controls.contains { $0.name.contains("Points ignorés") })
        #expect(!controls.contains { $0.name.contains(String(localized: checks[1].kind.title)) })
    }

    @Test func filesToCleanCanBeToldApart() async throws {
        let files = try fixture.makeFiles(["Downloads/film.mov": 2_000_000_000, "Downloads/installateur.dmg": 300_000_000])
        await models.largeFiles.cleanup.scan(fixture.state) { _ in files }
        expectDistinctNames(controls(on: .storage(.largeFiles)), containing: ["film.mov", "installateur.dmg", "Tout sélectionner", "Catégorie", "Taille"])
    }
}
