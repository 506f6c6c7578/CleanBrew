import Foundation
@testable import NucleusCore
import Testing
import TestSupport

@Suite struct DiagnosticsTests {
    private static var properties: [String: Any] { [
        "CurrentCapacity": 80, "CycleCount": 29, "Voltage": 12000, "InstantAmperage": NSNumber(value: Int64(-1500)),
        "ExternalConnected": true, "IsCharging": false, "AdapterDetails": ["Watts": 140],
    ] }

    @Test func readsBothBatteryLayouts() throws {
        let capacities: [String: Any] = ["DesignCapacity": 8000, "AppleRawMaxCapacity": 7200, "Temperature": 2729]
        for properties in [Self.properties.merging(capacities) { $1 }, Self.properties.merging(["BatteryData": capacities]) { $1 }] {
            let status = try #require(BatteryStatus(properties: properties))
            #expect(status.health == 0.9)
            #expect(status.power == -18)
            #expect(status.temperature == 27.29)
            #expect(status.adapterPower == 140)
            #expect(status.cycleCount == 29)
        }
        #expect(BatteryStatus(properties: Self.properties) == nil)
        let main = Self.properties.merging(["BatteryData": capacities.filter { $0.key != "Temperature" }]) { $1 }
        #expect(BatteryStatus(properties: main)?.temperature == nil)
        let status = BatteryStatus(properties: main, pack: ["BatteryData": ["Temperature": 3119, "DesignCapacity": 1]])
        #expect(status?.temperature == 31.19)
        #expect(status?.designCapacity == 8000)
    }

    @Test func recordsOneBatterySamplePerDay() async throws {
        let sandbox = try Sandbox()
        let history = BatteryHistory(layout: sandbox.layout)
        let status = try #require(BatteryStatus(properties: Self.properties.merging(["DesignCapacity": 100, "AppleRawMaxCapacity": 90]) { $1 }))
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let day = Date(timeIntervalSince1970: 1_700_000_000)
        for offset in [0, 60, 86400] { try await history.record(status, at: day.addingTimeInterval(TimeInterval(offset)), calendar: calendar) }
        #expect(await history.samples().map(\.date) == [day, day.addingTimeInterval(86400)])
    }

    @Test func measuresProcessorUsageBetweenTwoReadings() {
        let start = ProcessorTime(busy: [UInt32.max - 9, 0, 0], idle: 100)
        let end = ProcessorTime(busy: [10, 5, 0], idle: 175)
        #expect(end.usage(since: start) == 0.25)
        #expect(start.usage(since: start) == nil)
    }

    @Test func readsTheLoadOfThisMac() throws {
        #expect(ProcessorTime.current() != nil)
        let memory = try #require(MemoryUsage.current())
        #expect(memory.used > 0 && memory.used <= memory.total)
    }

    @Test func attributesSleepBlockersToTheirBeneficiary() {
        let player = Self.process(100, "/Applications/Player.app/Contents/MacOS/Player")
        let audio = Self.process(200, "/usr/sbin/coreaudiod", userID: 0)
        let inspector = SleepInspector(processes: StubProcesses([player, audio, Self.process(400, "/usr/libexec/runningboardd", userID: 0), Self.process(getpid(), "/Applications/Nucleus.app/Contents/MacOS/Nucleus")]))
        let blockers = inspector.blockers(among: [
            400: [["AssertType": "PreventUserIdleSystemSleep", "AssertName": "opening", "AssertLevel": 255, "AssertionOnBehalfOfPID": 100]],
            300: [["AssertType": "PreventUserIdleSystemSleep", "AssertLevel": 255, "AssertionOnBehalfOfPID": NSNumber(value: getpid())]],
            200: [
                ["AssertType": "PreventUserIdleSystemSleep", "AssertName": "audio", "AssertLevel": 255, "AssertionOnBehalfOfPID": 100],
                ["AssertType": "PreventUserIdleSystemSleep", "AssertName": "system", "AssertLevel": 255],
                ["AssertType": "UserIsActive", "AssertLevel": 255],
            ],
            100: [
                ["AssertType": "NoDisplaySleepAssertion", "AssertName": "com.apple.audio.x.context.preventuseridlesleep", "AssertLevel": 255],
                ["AssertType": "NoIdleSleepAssertion", "AssertName": "off", "AssertLevel": 0],
            ],
        ])
        #expect(blockers.map(\.process.pid) == [100, 100, 200])
        #expect(blockers.map(\.effect) == [.display, .system, .system])
        #expect(blockers.map(\.reasons) == [["Lecture ou enregistrement audio"], ["audio"], ["system"]])
        #expect(blockers.map(\.isFromMacOS) == [false, false, true])
    }

    @Test func readsLastSampleOfTop() async throws {
        let output = """
        PID    %CPU MEM
        100    0.0  1K
        Processes: 2 total

        PID    %CPU  MEM
        100    12.5  158M-
        200    99.0  7440K+
        300    1.0   N/A
        """
        #expect(ProcessMonitor.parse(output) == [
            .init(pid: 100, processorUsage: 12.5, memory: 158 << 20), .init(pid: 200, processorUsage: 99, memory: 7440 << 10),
        ])
        let runner = RecordingRunner { _ in CommandResult(output: Data(output.utf8)) }
        let processes = StubProcesses([Self.process(100, "/usr/local/bin/a"), Self.process(200, "/usr/local/bin/b")])
        let activities = try await ProcessMonitor(runner: runner, processes: processes, writtenBytes: { [100: 5] }).sample()
        #expect(activities.map(\.id) == [200, 100])
        #expect(activities.map(\.writesPerSecond) == [nil, 0])
        await #expect(throws: ProcessMonitorError.self) { try await ProcessMonitor(runner: RecordingRunner()).sample() }
    }

    @Test func measuresRealProcesses() async throws {
        let activities = try await ProcessMonitor().sample()
        let own = try #require(activities.first { $0.id == getpid() })
        #expect(own.memory > 0)
        #expect(own.writesPerSecond != nil)
    }

    static func process(_ pid: pid_t, _ path: String, userID: uid_t = getuid()) -> RunningProcess {
        RunningProcess(pid: pid, userID: userID, startDate: .distantPast, commandName: "", executable: URL(filePath: path))
    }
}

struct StubProcesses: ProcessControlling {
    private let known: [pid_t: RunningProcess]

    init(_ processes: [RunningProcess]) {
        known = Dictionary(uniqueKeysWithValues: processes.map { ($0.pid, $0) })
    }

    func process(_ pid: pid_t) -> RunningProcess? { known[pid] }
    func send(_ signal: Int32, to pid: pid_t) throws {}
}

@Suite struct LoginSessionTests {
    @Test func recognizesRecentSession() throws {
        guard let start = LoginSession.startDate() else { return }
        #expect(LoginSession.hasJustStarted(at: start.addingTimeInterval(30)))
        #expect(!LoginSession.hasJustStarted(at: start.addingTimeInterval(3600)))
    }
}
