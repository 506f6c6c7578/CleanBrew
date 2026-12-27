import Foundation

package enum ProcessStopError: DescribedError, Sendable {
    case protected(RunningProcess.Protection)
    case changed

    package var message: LocalizedStringResource {
        switch self {
        case let .protected(protection): "\(protection.explanation). Nucleus ne l'arrête pas."
        case .changed: "Ce processus n'est plus ouvert. Rien n'a été arrêté."
        }
    }
}

package struct ProcessStopService: Sendable {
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
        case stopped
        case stillRunning
    }

    private let processes: any ProcessControlling
    private let timeout: Duration

    package init(processes: any ProcessControlling = SystemProcessControl(), timeout: Duration = .seconds(5)) {
        self.processes = processes
        self.timeout = timeout
    }

    package func validate(_ process: RunningProcess) throws {
        if let protection = process.protection { throw ProcessStopError.protected(protection) }
        guard processes.process(process.pid) == process else { throw ProcessStopError.changed }
    }

    package func stop(_ process: RunningProcess, method: Method, dryRun: Bool) async throws -> Outcome {
        try validate(process)
        if dryRun { return .simulated }
        try processes.send(method.signal, to: process.pid)
        return await hasExited(process) ? .stopped : .stillRunning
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

extension ProcessStopService.Outcome {
    package func summary(of process: RunningProcess) -> LocalizedStringResource {
        switch self {
        case .simulated: "Simulation : \(process.name) serait arrêté, rien n'a été modifié."
        case .stopped: "\(process.name) est arrêté."
        case .stillRunning: "\(process.name) n'a pas répondu à la demande d'arrêt."
        }
    }

    package func logLine(for process: RunningProcess) -> LogLine {
        LogLine(self == .stillRunning ? .problem : .output, String(localized: summary(of: process)))
    }
}

extension RunningProcess {
    package var logName: String { "\(name) (PID \(pid))" }
}
