import Foundation

package enum NetworkInspectorError: DescribedError, Sendable {
    case unavailable

    package var message: LocalizedStringResource {
        "macOS n'a pas fourni la liste des connexions réseau"
    }
}

package struct NetworkInspector: Sendable {
    private static let command = Command(
        executable: URL(filePath: "/usr/bin/nettop"), arguments: ["-L", "1", "-n", "-J", "state"], timeout: .seconds(20)
    )

    private let runner: any CommandRunning
    private let processes: any ProcessControlling

    package init(runner: any CommandRunning = ProcessRunner(), processes: any ProcessControlling = SystemProcessControl()) {
        self.runner = runner
        self.processes = processes
    }

    package func snapshot() async throws -> NetworkSnapshot {
        let result = try await runner.run(Self.command)
        guard result.status == 0, !result.output.isEmpty else { throw NetworkInspectorError.unavailable }
        return NetworkSnapshot(sockets: sockets(in: result.outputText))
    }

    private func sockets(in output: String) -> [NetworkSocket] {
        var process: RunningProcess?
        return output.split(separator: "\n").compactMap { line in
            if let match = line.wholeMatch(of: #/(tcp|udp|quic)([46]) (.+)<->(.+),([^,]*),/#) {
                let separator: Character = match.2 == "4" ? ":" : "."
                guard let process,
                      let local = Self.endpoint(match.3, separator: separator),
                      let remote = Self.endpoint(match.4, separator: separator)
                else { return nil }
                return NetworkSocket(
                    process: process,
                    transport: match.1 == "tcp" ? .tcp : .udp,
                    local: local,
                    remote: remote,
                    state: String(match.5)
                )
            }
            process = line.wholeMatch(of: #/.*\.(\d+),[^,]*,/#).flatMap { pid_t($0.1) }.flatMap(processes.process)
            return nil
        }
    }

    private static func endpoint(_ text: Substring, separator: Character) -> NetworkEndpoint? {
        guard let index = text.lastIndex(of: separator) else { return nil }
        let port = text[text.index(after: index)...]
        guard port == "*" || UInt16(port) != nil else { return nil }
        return NetworkEndpoint(host: String(text[..<index]), port: UInt16(port))
    }
}
