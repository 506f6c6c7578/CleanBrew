import Foundation
import os

package struct SessionRunner: CommandRunning {
    package init() {}

    package func events(for command: Command) -> AsyncThrowingStream<CommandEvent, any Error> {
        AsyncThrowingStream { continuation in
            let output = Pipe()
            let error = Pipe()
            let completion = DispatchGroup()
            let process: SessionProcess
            do {
                process = try SessionProcess(command, output: output.fileHandleForWriting, error: error.fileHandleForWriting)
                try output.fileHandleForWriting.close()
                try error.fileHandleForWriting.close()
            } catch {
                continuation.finish(throwing: error)
                return
            }
            continuation.onTermination = { reason in
                if case .cancelled = reason { process.hangUp() }
            }
            ProcessRunner.forward(output.fileHandleForReading, in: completion) { continuation.yield(.output($0)) }
            ProcessRunner.forward(error.fileHandleForReading, in: completion) { continuation.yield(.error($0)) }
            completion.notify(queue: ProcessRunner.queue) {
                continuation.yield(.exit(process.waitForExit()))
                continuation.finish()
            }
        }
    }
}

private final class SessionProcess: Sendable {
    private let identifier: pid_t
    private let isRunning = OSAllocatedUnfairLock(initialState: true)

    init(_ command: Command, output: FileHandle, error: FileHandle) throws {
        var actions: posix_spawn_file_actions_t?
        var attributes: posix_spawnattr_t?
        try Self.check(posix_spawn_file_actions_init(&actions))
        defer { posix_spawn_file_actions_destroy(&actions) }
        try Self.check(posix_spawnattr_init(&attributes))
        defer { posix_spawnattr_destroy(&attributes) }

        try Self.check(posix_spawn_file_actions_addopen(&actions, STDIN_FILENO, "/dev/null", O_RDONLY, 0))
        try Self.check(posix_spawn_file_actions_adddup2(&actions, output.fileDescriptor, STDOUT_FILENO))
        try Self.check(posix_spawn_file_actions_adddup2(&actions, error.fileDescriptor, STDERR_FILENO))

        var blockedSignals = sigset_t()
        var defaultSignals = sigset_t()
        sigemptyset(&blockedSignals)
        sigfillset(&defaultSignals)
        try Self.check(posix_spawnattr_setsigmask(&attributes, &blockedSignals))
        try Self.check(posix_spawnattr_setsigdefault(&attributes, &defaultSignals))
        let flags = POSIX_SPAWN_SETSID | POSIX_SPAWN_CLOEXEC_DEFAULT | POSIX_SPAWN_SETSIGMASK | POSIX_SPAWN_SETSIGDEF
        try Self.check(posix_spawnattr_setflags(&attributes, Int16(flags)))

        let path = command.executable.path
        let arguments = ([path] + command.arguments).map { strdup($0) } + [nil]
        let environment = command.environment.map { strdup("\($0.key)=\($0.value)") } + [nil]
        defer { (arguments + environment).forEach { free($0) } }
        var identifier = pid_t()
        try Self.check(posix_spawn(&identifier, path, &actions, &attributes, arguments, environment))
        self.identifier = identifier
    }

    func hangUp() {
        isRunning.withLock { isRunning in
            if isRunning { _ = kill(-identifier, SIGHUP) }
        }
    }

    func waitForExit() -> Int32 {
        var information = siginfo_t()
        while waitid(P_PID, id_t(identifier), &information, WEXITED | WNOWAIT) == -1, errno == EINTR {}
        return isRunning.withLock { isRunning in
            isRunning = false
            var status: Int32 = 0
            guard waitpid(identifier, &status, 0) == identifier else { return -1 }
            let signal = status & 0x7F
            return signal == 0 ? (status >> 8) & 0xFF : signal
        }
    }

    private static func check(_ code: Int32) throws {
        if code != 0 { throw POSIXError(POSIXErrorCode(rawValue: code) ?? .EINVAL) }
    }
}
