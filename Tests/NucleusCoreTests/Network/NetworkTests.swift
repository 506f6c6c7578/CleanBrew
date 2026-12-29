import Foundation
@testable import NucleusCore
import Testing
import TestSupport

@Suite struct NetworkTests {
    private static let node = process(100, "/opt/homebrew/bin/node")
    private static let helper = process(200, "/Applications/Acme.app/Contents/Frameworks/Helper.app/Contents/MacOS/Acme Helper")

    @Test func groupsListeningPorts() async throws {
        let snapshot = try await snapshot(of: """
        ,state,
        node.100,,
        tcp4 127.0.0.1:3000<->*:*,Listen,
        tcp6 ::1.3000<->*.*,Listen,
        tcp6 *.8080<->*.*,Listen,
        udp4 *:5353<->*:*,,
        udp4 *:*<->*:*,,
        tcp4 127.0.0.1:3000<->127.0.0.1:50000,Established,
        inconnu.999,,
        tcp4 *:9000<->*:*,Listen,
        """)
        #expect(snapshot.ports.map(\.number) == [3000, 5353, 8080])
        #expect(snapshot.ports.map(\.transport) == [.tcp, .udp, .tcp])
        #expect(snapshot.ports.map(\.hosts) == [["127.0.0.1", "::1"], ["*"], ["*"]])
        #expect(snapshot.ports.map(\.isReachableFromNetwork) == [false, true, true])
        #expect(snapshot.applications.isEmpty)
    }

    @Test func groupsRemoteConnectionsByApplication() async throws {
        let snapshot = try await snapshot(of: """
        ,state,
        Acme, Helper (Pl.200,,
        tcp4 192.168.1.2:50000<->93.184.215.14:443,Established,
        tcp4 192.168.1.2:50001<->93.184.215.14:443,Established,
        tcp4 192.168.1.2:50002<->93.184.215.15:443,CloseWait,
        quic4 192.168.1.2:50003<->93.184.215.14:443,,
        tcp6 fe80::1%en0.50004<->fe80::2%en0.65091,Established,
        node.100,,
        tcp4 127.0.0.1:50005<->127.0.0.1:3000,Established,
        """)
        let application = try #require(snapshot.applications.first)
        #expect(snapshot.applications.count == 1)
        #expect(application.name == "Acme")
        #expect(application.application?.path == "/Applications/Acme.app")
        #expect(application.connections.map(\.endpoint.label) == ["93.184.215.14:443", "93.184.215.14:443", "[fe80::2%en0]:65091"])
        #expect(application.connections.map(\.transport) == [.tcp, .udp, .tcp])
        #expect(application.connections.map(\.count) == [2, 1, 1])
    }

    @Test func reportsUnavailableInventory() async {
        for result in [CommandResult(status: 1), CommandResult()] {
            await #expect(throws: NetworkInspectorError.self) {
                try await NetworkInspector(runner: RecordingRunner { _ in result }).snapshot()
            }
        }
    }

    @Test(arguments: [
        ("127.0.0.1", NetworkEndpoint.Reach.thisMac), ("::1", .thisMac), ("::ffff:127.0.0.1", .thisMac),
        ("10.0.0.4", .localNetwork), ("172.31.0.1", .localNetwork), ("192.168.1.2", .localNetwork),
        ("100.100.0.1", .localNetwork), ("fe80::1%en0", .localNetwork), ("fd00::1", .localNetwork),
        ("172.32.0.1", .internet), ("93.184.215.14", .internet), ("2606:4700::1111", .internet),
    ])
    func classifiesAddresses(host: String, reach: NetworkEndpoint.Reach) {
        #expect(NetworkEndpoint(host: host, port: 443).reach == reach)
    }

    @Test func protectsSystemProcesses() {
        #expect(Self.node.protection == nil)
        #expect(Self.process(1, "/sbin/launchd").protection == .macOS)
        #expect(Self.process(300, "/usr/local/bin/tool", userID: 0).protection == .macOS)
        #expect(Self.process(300, "/System/Library/CoreServices/AirPlay Receiver.app/Contents/MacOS/AirPlay Receiver").protection == .macOS)
        #expect(Self.process(300, "/usr/libexec/rapportd").protection == .macOS)
        #expect(Self.process(300, "/usr/local/bin/tool", userID: getuid() + 1).protection == .otherUser)
        #expect(Self.process(300, nil).protection == .unidentified)
        #expect(Self.process(getpid(), "/Applications/Nucleus.app/Contents/MacOS/Nucleus").protection == .nucleus)
    }

    @Test func namesProcesses() {
        #expect(Self.process(300, "/x/versions/2.1.0", command: "claude").name == "claude")
        #expect(Self.process(300, "/x/Code Helper (Plugin)", command: "Code Helper (Plu").name == "Code Helper (Plugin)")
        #expect(Self.helper.ownerName == "Acme")
    }

    @Test func releasesPortOnlyWhenAllowed() async throws {
        let processes = FakeProcesses([Self.node])
        let service = service(processes, holders: [Self.node])
        guard case .simulated = try await service.release(port(of: Self.node), method: .force, dryRun: true) else {
            Issue.record("La simulation doit rester sans effet")
            return
        }
        #expect(processes.signals.isEmpty)

        let system = Self.process(300, "/usr/libexec/rapportd")
        await #expect(throws: ProcessStopError.self) {
            try await self.service(processes, holders: [system]).release(port(of: system), method: .force, dryRun: false)
        }
        #expect(processes.signals.isEmpty)

        guard case .released = try await service.release(port(of: Self.node), method: .terminate, dryRun: false) else {
            Issue.record("Le port doit être libéré")
            return
        }
        #expect(processes.signals == [SIGTERM])
    }

    @Test func refusesReusedPIDAndReleasedPort() async {
        let successor = Self.process(100, "/opt/homebrew/bin/node", startDate: .distantFuture)
        let reused = FakeProcesses([successor])
        let idle = FakeProcesses([Self.node])
        await #expect(throws: ProcessStopError.self) {
            try await service(reused, holders: [successor]).release(port(of: Self.node), method: .force, dryRun: false)
        }
        await #expect(throws: PortReleaseError.self) {
            try await service(idle, holders: []).release(port(of: Self.node), method: .force, dryRun: false)
        }
        #expect(reused.signals.isEmpty)
        #expect(idle.signals.isEmpty)
    }

    @Test func reportsStubbornAndRestartedProcesses() async throws {
        let stubborn = FakeProcesses([Self.node], ignoresSignals: true)
        guard case .stillRunning = try await service(stubborn, holders: [Self.node])
            .release(port(of: Self.node), method: .terminate, dryRun: false)
        else {
            Issue.record("Le processus doit être signalé comme toujours ouvert")
            return
        }
        let successor = Self.process(101, "/opt/homebrew/bin/node")
        guard case let .takenOver(process) = try await service(FakeProcesses([Self.node, successor]), holders: [Self.node, successor])
            .release(port(of: Self.node), method: .terminate, dryRun: false)
        else {
            Issue.record("Le port doit être signalé comme de nouveau occupé")
            return
        }
        #expect(process == successor)
    }

    @Test func ignoresProcessBeingClosed() async throws {
        let closing = RunningProcess(pid: 100, userID: getuid(), startDate: .distantPast, commandName: "node", executable: nil)
        let processes = FakeProcesses([Self.node], successor: closing)
        guard case .stillRunning = try await service(processes, holders: [Self.node])
            .release(port(of: Self.node), method: .terminate, dryRun: false)
        else {
            Issue.record("Un processus en cours de fermeture n'est pas un nouveau processus")
            return
        }
    }

    @Test func stopsRealProcess() async throws {
        let sleeper = Process()
        sleeper.executableURL = URL(filePath: "/bin/sleep")
        sleeper.arguments = ["60"]
        try sleeper.run()
        defer { if sleeper.isRunning { sleeper.terminate() } }
        let control = SystemProcessControl()
        let process = try #require(control.process(sleeper.processIdentifier))
        #expect(process.name == "sleep")
        #expect(process.executable?.path == "/bin/sleep")
        #expect(process.userID == getuid())
        guard case .released = try await service(control, holders: [process]).release(port(of: process), method: .terminate, dryRun: false)
        else {
            Issue.record("Le processus doit être arrêté")
            return
        }
        #expect(control.process(process.pid) != process)
    }

    private static func process(
        _ pid: pid_t, _ path: String?, userID: uid_t = getuid(), startDate: Date = .distantPast, command: String = ""
    ) -> RunningProcess {
        RunningProcess(
            pid: pid, userID: userID, startDate: startDate, commandName: command, executable: path.map { URL(filePath: $0) }
        )
    }

    private func port(of process: RunningProcess) -> ListeningPort {
        ListeningPort(number: 3000, transport: .tcp, hosts: ["*"], process: process)
    }

    private func snapshot(of output: String) async throws -> NetworkSnapshot {
        let runner = RecordingRunner { _ in CommandResult(output: Data(output.utf8)) }
        return try await NetworkInspector(runner: runner, processes: FakeProcesses([Self.node, Self.helper])).snapshot()
    }

    private func service(_ processes: any ProcessControlling, holders: [RunningProcess]) -> PortReleaseService {
        let output = ",state,\n" + holders.map { "x.\($0.pid),,\ntcp4 *:3000<->*:*,Listen,\n" }.joined()
        let runner = RecordingRunner { _ in CommandResult(output: Data(output.utf8)) }
        return PortReleaseService(runner: runner, processes: processes, timeout: .seconds(1))
    }
}

private final class FakeProcesses: ProcessControlling, @unchecked Sendable {
    private let lock = NSLock()
    private let ignoresSignals: Bool
    private var running: [pid_t: RunningProcess]
    private var received: [Int32] = []
    private let successor: RunningProcess?

    init(_ processes: [RunningProcess], ignoresSignals: Bool = false, successor: RunningProcess? = nil) {
        self.successor = successor
        running = Dictionary(uniqueKeysWithValues: processes.map { ($0.pid, $0) })
        self.ignoresSignals = ignoresSignals
    }

    var signals: [Int32] { lock.withLock { received } }

    func process(_ pid: pid_t) -> RunningProcess? { lock.withLock { running[pid] } }

    func send(_ signal: Int32, to pid: pid_t) throws {
        lock.withLock {
            received.append(signal)
            if !ignoresSignals { running[pid] = successor }
        }
    }
}
