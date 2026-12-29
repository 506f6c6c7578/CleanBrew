import Foundation

package struct ProcessActivity: Identifiable, Hashable, Sendable {
    package let process: RunningProcess
    package let processorUsage: Double
    package let memory: Int64
    package let writesPerSecond: Int64?

    package var id: pid_t { process.pid }
}

package enum ProcessMonitorError: DescribedError, Sendable {
    case unavailable

    package var message: LocalizedStringResource { "macOS n'a pas fourni la liste des processus" }
}

package struct ProcessMonitor: Sendable {
    struct Measure: Equatable {
        let pid: pid_t
        let processorUsage: Double
        let memory: Int64
    }

    private static let command = Command(
        executable: URL(filePath: "/usr/bin/top"),
        arguments: ["-l", "2", "-s", "2", "-stats", "pid,cpu,mem"],
        timeout: .seconds(30)
    )

    private let runner: any CommandRunning
    private let processes: any ProcessControlling
    private let writtenBytes: @Sendable () -> [pid_t: UInt64]

    package init(runner: any CommandRunning = ProcessRunner(), processes: any ProcessControlling = SystemProcessControl()) {
        self.init(runner: runner, processes: processes, writtenBytes: Self.systemWrittenBytes)
    }

    init(runner: any CommandRunning, processes: any ProcessControlling, writtenBytes: @escaping @Sendable () -> [pid_t: UInt64]) {
        self.runner = runner
        self.processes = processes
        self.writtenBytes = writtenBytes
    }

    package func sample() async throws -> [ProcessActivity] {
        let start = ContinuousClock.now
        let before = writtenBytes()
        let result = try await runner.run(Self.command)
        let after = writtenBytes()
        let duration = (ContinuousClock.now - start) / .seconds(1)
        let measures = Self.parse(result.outputText)
        guard result.status == 0, !measures.isEmpty else { throw ProcessMonitorError.unavailable }
        return measures.compactMap { measure in
            guard let process = processes.process(measure.pid) else { return nil }
            return ProcessActivity(
                process: process,
                processorUsage: measure.processorUsage,
                memory: measure.memory,
                writesPerSecond: Self.rate(from: before[measure.pid], to: after[measure.pid], during: duration)
            )
        }
        .sorted { ($0.processorUsage, $0.memory) > ($1.processorUsage, $1.memory) }
    }

    static func parse(_ output: String) -> [Measure] {
        let lines = output.split(separator: "\n")
        guard let header = lines.lastIndex(where: { $0.hasPrefix("PID") }) else { return [] }
        return lines[lines.index(after: header)...].compactMap { line in
            let columns = line.split(separator: " ")
            guard columns.count == 3, let pid = pid_t(columns[0]), let usage = Double(columns[1]), let memory = bytes(columns[2])
            else { return nil }
            return Measure(pid: pid, processorUsage: usage, memory: memory)
        }
    }

    private static func bytes(_ text: Substring) -> Int64? {
        guard let match = text.wholeMatch(of: #/(\d+)([BKMGT])[+-]?/#), let value = Int64(match.1) else { return nil }
        let exponent = ["B", "K", "M", "G", "T"].firstIndex(of: String(match.2)) ?? 0
        return value << (10 * Int64(exponent))
    }

    private static func rate(from before: UInt64?, to after: UInt64?, during duration: Double) -> Int64? {
        guard let before, let after, after >= before, duration > 0 else { return nil }
        return Int64(Double(after - before) / duration)
    }

    @Sendable private static func systemWrittenBytes() -> [pid_t: UInt64] {
        SystemProcessControl.identifiers().reduce(into: [:]) { written, pid in
            var usage = rusage_info_v4()
            let status = withUnsafeMutablePointer(to: &usage) { pointer in
                pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V4, $0) }
            }
            if status == 0 { written[pid] = usage.ri_diskio_byteswritten }
        }
    }
}
