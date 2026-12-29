import Foundation
@testable import NucleusCore
import Testing
import TestSupport

@Suite struct CrashReportTests {
    private static let url = URL(filePath: "/tmp/rapport.ips")

    private func report(
        name: String = "Éditeur",
        identifier: String = "com.editeur.app",
        type: String = "309",
        date: String = "2026-12-20 10:00:00.00 +0100",
        simulated: Int = 0,
        program: String = "/Applications/Éditeur.app/Contents/MacOS/Éditeur",
        body: String = #""exception":{"type":"EXC_BAD_ACCESS"}"#
    ) -> Data {
        Data("""
        {"app_name":"\(name)","timestamp":"\(date)","app_version":"1.2","bug_type":"\(type)","bundleID":"\(identifier)","is_simulated":\(simulated)}
        {"procPath":"\(program)",\(body)}
        """.utf8)
    }

    @Test func readsAReport() throws {
        let crash = try #require(CrashReportService.report(at: Self.url, report()))
        #expect(crash.name == "Éditeur")
        #expect(crash.bundleIdentifier == "com.editeur.app")
        #expect(crash.version == "1.2")
        #expect(crash.cause == .memoryAccess)
        #expect(!crash.isFromMacOS)
        #expect(crash.date == Date(timeIntervalSince1970: 1_797_757_200))
    }

    @Test func explainsTheCause() {
        func cause(_ body: String) -> CrashReport.Cause? { CrashReportService.report(at: Self.url, report(body: body))?.cause }
        #expect(cause(#""exception":{"type":"EXC_CRASH"},"termination":{"namespace":"DYLD"}"#) == .missingLibrary)
        #expect(cause(#""exception":{"type":"EXC_BAD_ACCESS"},"termination":{"namespace":"CODESIGNING"}"#) == .invalidSignature)
        #expect(cause(#""exception":{"type":"EXC_BREAKPOINT"}"#) == .internalError)
        #expect(cause(#""exception":{"type":"EXC_CRASH"}"#) == .stopped)
        #expect(cause(#""autre":1"#) == .unknown)
    }

    @Test func ignoresOtherReports() {
        #expect(CrashReportService.report(at: Self.url, report(type: "298")) == nil)
        #expect(CrashReportService.report(at: Self.url, report(simulated: 1)) == nil)
        #expect(CrashReportService.report(at: Self.url, report(date: "hier")) == nil)
        #expect(CrashReportService.report(at: Self.url, Data("texte".utf8)) == nil)
        #expect(CrashReportService.report(at: Self.url, Data()) == nil)
    }

    @Test func recognisesProgramsFromMacOS() {
        let system = report(identifier: "", program: "/usr/libexec/service")
        #expect(CrashReportService.report(at: Self.url, system)?.isFromMacOS == true)
        #expect(CrashReportService.report(at: Self.url, report(identifier: "com.apple.finder"))?.isFromMacOS == true)
    }

    @Test func groupsReportsByProgram() async throws {
        let sandbox = try Sandbox()
        let folder = sandbox.library("Logs/DiagnosticReports")
        for day in 18 ... 20 {
            try sandbox.makeFile(folder.appending(path: "a\(day).ips"), contents: report(date: "2026-12-\(day) 10:00:00.00 +0100"))
        }
        try sandbox.makeFile(folder.appending(path: "Retired/b.ips"), contents: report(name: "Autre", identifier: "com.autre.app", date: "2026-12-21 10:00:00.00 +0100"))
        try sandbox.makeFile(folder.appending(path: "notes.txt"), contents: report())
        let app = URL(filePath: "/Applications/Éditeur.app")
        let service = CrashReportService(layout: sandbox.layout, runtime: StubRuntime(installed: ["com.editeur.app": [app]]))
        let programs = await service.programs()
        #expect(programs.map(\.name) == ["Autre", "Éditeur"])
        let editor = try #require(programs.last)
        #expect(editor.location == app)
        #expect(editor.reports.count == 3)
        #expect(editor.lastDate == editor.reports.map(\.date).max())
        #expect(editor.isFrequent(at: editor.lastDate))
        #expect(!editor.isFrequent(at: editor.lastDate.addingTimeInterval(6 * 86400)))
    }
}
