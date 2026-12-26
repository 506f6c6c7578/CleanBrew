import Foundation

package enum PortReleaseError: DescribedError, Sendable {
    case protected(RunningProcess.Protection)
    case changed

    package var message: LocalizedStringResource {
        switch self {
        case let .protected(protection): "\(protection.explanation). Nucleus ne l'arrête pas."
        case .changed: "Ce processus n'utilise plus ce port. Rien n'a été arrêté."
        }
    }
}

package struct PortReleaseService: Sendable {
    package enum Method: Sendable {
        case terminate
        case force

        var signal: Int32 {
            switch self {
            case .terminate: SIGTERM
            case .force: SIGKILL
            }
        }
    }

    package enum Outcome: Sendable {
        case simulated
        case released
        case stillRunning
        case takenOver(by: RunningProcess)
    }

    private let inspector: NetworkInspector
    private let processes: any ProcessControlling
    private let timeout: Duration

    package init(
        runner: any CommandRunning = ProcessRunner(),
        processes: any ProcessControlling = SystemProcessControl(),
        timeout: Duration = .seconds(5)
    ) {
        inspector = NetworkInspector(runner: runner, processes: processes)
        self.processes = processes
        self.timeout = timeout
    }

    package func release(_ port: ListeningPort, method: Method, dryRun: Bool) async throws -> Outcome {
        if let protection = port.process.protection { throw PortReleaseError.protected(protection) }
        guard try await holder(of: port, where: { $0 == port.process }) != nil,
              processes.process(port.process.pid) == port.process
        else { throw PortReleaseError.changed }
        if dryRun { return .simulated }

        try processes.send(method.signal, to: port.process.pid)
        guard await hasExited(port.process) else { return .stillRunning }
        return try await holder(of: port) { !$0.isSameInstance(as: port.process) }.map(Outcome.takenOver) ?? .released
    }

    private func holder(of port: ListeningPort, where matches: (RunningProcess) -> Bool) async throws -> RunningProcess? {
        try await inspector.snapshot().ports
            .first { $0.number == port.number && $0.transport == port.transport && matches($0.process) }?
            .process
    }

    private func isRunning(_ process: RunningProcess) -> Bool {
        processes.process(process.pid)?.isSameInstance(as: process) == true
    }

    private func hasExited(_ process: RunningProcess) async -> Bool {
        let deadline = ContinuousClock.now + timeout
        while isRunning(process), ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(100))
            if Task.isCancelled { break }
        }
        return !isRunning(process)
    }
}
