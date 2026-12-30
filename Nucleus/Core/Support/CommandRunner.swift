import Foundation

package struct Command: Hashable, Sendable {
    package let executable: URL
    package let arguments: [String]
    package let environment: [String: String]
    package let timeout: Duration?
    package let input: Data?

    package init(
        executable: URL, arguments: [String], environment: [String: String] = [:], timeout: Duration? = nil, input: Data? = nil
    ) {
        self.executable = executable
        self.arguments = arguments
        self.environment = environment
        self.timeout = timeout
        self.input = input
    }
}

package enum CommandError: DescribedError, Hashable, Sendable {
    case timedOut(String)
    case outputTooLarge(String)

    package var message: LocalizedStringResource {
        switch self {
        case let .timedOut(name): "\(name) n'a pas répondu à temps"
        case let .outputTooLarge(name): "\(name) a renvoyé trop de données"
        }
    }
}

package enum CommandEvent: Sendable {
    case output(Data)
    case error(Data)
    case exit(Int32)
}

package struct CommandResult: Sendable {
    package let output: Data
    package let error: Data
    package let status: Int32

    package init(output: Data = Data(), error: Data = Data(), status: Int32 = 0) {
        self.output = output
        self.error = error
        self.status = status
    }

    package var outputText: String { String(decoding: output, as: UTF8.self) }
    package var errorText: String { String(decoding: error, as: UTF8.self) }
}

package protocol CommandRunning: Sendable {
    func events(for command: Command) -> AsyncThrowingStream<CommandEvent, any Error>
}

extension CommandRunning {
    package func run(_ command: Command, maximumOutput: Int = 64 << 20) async throws -> CommandResult {
        var output = Data()
        var error = Data()
        var status: Int32?
        for try await event in events(for: command) {
            switch event {
            case let .output(data): output.append(data)
            case let .error(data): error.append(data)
            case let .exit(code): status = code
            }
            guard output.count + error.count <= maximumOutput else {
                throw CommandError.outputTooLarge(command.executable.lastPathComponent)
            }
        }
        guard let status else { throw CancellationError() }
        return CommandResult(output: output, error: error, status: status)
    }

    package func run(_ command: Command, onLine: @Sendable (String) async -> Void) async throws -> Int32 {
        var outputLines = LineBuffer()
        var errorLines = LineBuffer()
        var status: Int32?
        for try await event in events(for: command) {
            switch event {
            case let .output(data):
                for line in outputLines.append(data) { await onLine(line) }
            case let .error(data):
                for line in errorLines.append(data) { await onLine(line) }
            case let .exit(code):
                status = code
            }
        }
        for line in [outputLines.flush(), errorLines.flush()].compactMap({ $0 }) { await onLine(line) }
        guard let status else { throw CancellationError() }
        return status
    }
}

struct LineBuffer {
    private var pending = Data()

    mutating func append(_ data: Data) -> [String] {
        pending.append(data)
        var segments = pending.split(separator: UInt8(ascii: "\n"), omittingEmptySubsequences: false)
        pending = segments.popLast().map { Data($0) } ?? Data()
        return segments.map(Self.text)
    }

    mutating func flush() -> String? {
        defer { pending = Data() }
        return pending.isEmpty ? nil : Self.text(from: pending)
    }

    private static func text(from data: Data) -> String {
        let line = String(decoding: data, as: UTF8.self).trimmingCharacters(in: ["\r"])
        let visible = line.split(separator: "\r").last.map(String.init) ?? line
        return visible.replacing(#/\u{1B}\[[0-9;?]*[A-Za-z]/#, with: "")
    }
}

package struct ProcessRunner: CommandRunning {
    static let queue = DispatchQueue(label: "Nucleus.ProcessRunner", attributes: .concurrent)

    package init() {}

    package func events(for command: Command) -> AsyncThrowingStream<CommandEvent, any Error> {
        AsyncThrowingStream { continuation in
            let process = Process()
            let output = Pipe()
            let error = Pipe()
            let input = command.input.map { _ in Pipe() }
            let completion = DispatchGroup()

            process.executableURL = command.executable
            process.arguments = command.arguments
            process.environment = command.environment
            process.standardInput = input ?? FileHandle.nullDevice
            process.standardOutput = output
            process.standardError = error
            process.terminationHandler = { _ in completion.leave() }

            completion.enter()
            do {
                try process.run()
            } catch {
                completion.leave()
                continuation.finish(throwing: error)
                return
            }

            if let input, let data = command.input { Self.send(data, to: input.fileHandleForWriting) }
            Self.forward(output.fileHandleForReading, in: completion) { continuation.yield(.output($0)) }
            Self.forward(error.fileHandleForReading, in: completion) { continuation.yield(.error($0)) }

            completion.notify(queue: Self.queue) {
                continuation.yield(.exit(process.terminationStatus))
                continuation.finish()
            }
            continuation.onTermination = { reason in
                if case .cancelled = reason, process.isRunning { process.terminate() }
            }
            if let timeout = command.timeout {
                Self.queue.asyncAfter(deadline: .now() + timeout / .seconds(1)) {
                    guard process.isRunning else { return }
                    process.terminate()
                    continuation.finish(throwing: CommandError.timedOut(command.executable.lastPathComponent))
                }
            }
        }
    }

    private static func send(_ data: Data, to handle: FileHandle) {
        _ = fcntl(handle.fileDescriptor, F_SETNOSIGPIPE, 1)
        queue.async {
            try? handle.write(contentsOf: data)
            try? handle.close()
        }
    }

    static func forward(
        _ handle: FileHandle,
        in completion: DispatchGroup,
        _ yield: @escaping @Sendable (Data) -> Void
    ) {
        queue.async(group: completion) {
            while case let data = handle.availableData, !data.isEmpty { yield(data) }
        }
    }
}
