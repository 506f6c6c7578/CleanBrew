import Foundation

package enum PortReleaseError: DescribedError, Sendable {
    case changed

    package var message: LocalizedStringResource {
        "Ce processus n'utilise plus ce port. Rien n'a été arrêté."
    }
}

package struct PortReleaseService: Sendable {
    package enum Outcome: Sendable {
        case simulated
        case released
        case stillRunning
        case takenOver(by: RunningProcess)
    }

    private let inspector: NetworkInspector
    private let stopper: ProcessStopService

    package init(
        runner: any CommandRunning = ProcessRunner(),
        processes: any ProcessControlling = SystemProcessControl(),
        timeout: Duration = .seconds(5)
    ) {
        inspector = NetworkInspector(runner: runner, processes: processes)
        stopper = ProcessStopService(processes: processes, timeout: timeout)
    }

    package func release(_ port: ListeningPort, method: ProcessStopService.Method, dryRun: Bool) async throws -> Outcome {
        try stopper.validate(port.process)
        guard try await holder(of: port, where: { $0 == port.process }) != nil else { throw PortReleaseError.changed }
        return switch try await stopper.stop(port.process, method: method, dryRun: dryRun) {
        case .simulated: .simulated
        case .stillRunning: .stillRunning
        case .stopped: try await holder(of: port) { !$0.isSameInstance(as: port.process) }.map(Outcome.takenOver) ?? .released
        }
    }

    private func holder(of port: ListeningPort, where matches: (RunningProcess) -> Bool) async throws -> RunningProcess? {
        try await inspector.snapshot().ports
            .first { $0.number == port.number && $0.transport == port.transport && matches($0.process) }?
            .process
    }
}

extension PortReleaseService.Outcome {
    package func logLines(for port: ListeningPort) -> [LogLine] {
        switch self {
        case .simulated: [ProcessStopService.Outcome.simulated.logLine(for: port.process)]
        case .released: [ProcessStopService.Outcome.stopped.logLine(for: port.process)]
        case .stillRunning: [ProcessStopService.Outcome.stillRunning.logLine(for: port.process)]
        case let .takenOver(process):
            [
                ProcessStopService.Outcome.stopped.logLine(for: port.process),
                LogLine(.problem, String(localized: "Le port \(port.number) est de nouveau occupé") + " (\(process.logName))"),
            ]
        }
    }
}
