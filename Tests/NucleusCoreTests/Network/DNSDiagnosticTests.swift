import Foundation
@testable import NucleusCore
import Testing
import TestSupport

@Suite struct DNSDiagnosticTests {
    private static let answer = """
    ;; Got answer:
    ;; ->>HEADER<<- opcode: QUERY, status: NOERROR, id: 1
    www.exemple.fr.\t300\tIN\tCNAME\texemple.fr.
    exemple.fr.\t300\tIN\tA\t93.184.215.14
    ;; Query time: 12 msec
    """

    @Test(arguments: [
        ("exemple.fr", "exemple.fr"), (" WWW.Exemple.fr. ", "www.exemple.fr"), ("https://exemple.fr:8443/page?a=b", "exemple.fr"),
        ("_dmarc.exemple.fr", "_dmarc.exemple.fr"),
    ])
    func readsTheDomain(input: String, expected: String) throws {
        #expect(try DNSDiagnostic.domain(from: input) == expected)
    }

    @Test(arguments: ["", "localhost", "192.168.1.1", "[::1]", "-x.exemple.fr", "+trace", "@1.1.1.1", "a..fr", "exemple.fr; ls", "exemple .fr"])
    func refusesWhatIsNotADomain(input: String) {
        #expect(throws: DNSError.invalidDomain) { try DNSDiagnostic.domain(from: input) }
    }

    @Test func convertsInternationalDomains() throws {
        #expect(try DNSDiagnostic.domain(from: "académie.fr") == "xn--acadmie-eya.fr")
    }

    @Test func readsAnAnswer() {
        #expect(DNSDiagnostic.parse(Self.answer) == DNSReply(status: .resolved, addresses: ["93.184.215.14"], duration: .milliseconds(12)))
        #expect(DNSDiagnostic.parse(";; status: NOERROR, id: 1").status == .noAddress)
        #expect(DNSDiagnostic.parse(";; status: NXDOMAIN, id: 1").status == .unknownDomain)
        #expect(DNSDiagnostic.parse(";; status: REFUSED, id: 1").status == .refused)
        #expect(DNSDiagnostic.parse(";; status: SERVFAIL, id: 1").status == .failed)
        #expect(DNSDiagnostic.parse(";; connection timed out; no servers could be reached").status == .unanswered)
    }

    @Test func asksEveryServerForBothKindsOfAddress() async throws {
        let runner = RecordingRunner { command in
            command.arguments[0] == "@1.1.1.1" ? CommandResult(output: Data(Self.answer.utf8)) : CommandResult(status: 9)
        }
        let system = DNSReply(status: .resolved, addresses: ["93.184.215.14"], duration: nil)
        let report = try await DNSDiagnostic(runner: runner, servers: ["1.1.1.1", "9.9.9.9"]) { _ in system }.report(for: "https://exemple.fr/")
        #expect(report.domain == "exemple.fr")
        #expect(report.system == system)
        #expect(report.servers.map(\.server) == ["1.1.1.1", "9.9.9.9"])
        #expect(report.servers.map(\.reply.status) == [.resolved, .unanswered])
        #expect(runner.commands.count == 4)
        #expect(runner.commands.allSatisfy { $0.timeout != nil && $0.arguments.contains("exemple.fr.") })
    }

    @Test func contactsNobodyForAnInvalidDomain() async {
        let runner = RecordingRunner()
        let diagnostic = DNSDiagnostic(runner: runner, servers: ["1.1.1.1"]) { _ in DNSReply(status: .failed, addresses: [], duration: nil) }
        await #expect(throws: DNSError.invalidDomain) { try await diagnostic.report(for: "+trace") }
        #expect(runner.commands.isEmpty)
    }
}
