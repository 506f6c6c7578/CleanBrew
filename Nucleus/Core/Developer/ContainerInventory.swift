import Foundation

package struct Container: Identifiable, Hashable, Sendable {
    package enum State: String, Sendable {
        case running
        case paused
        case restarting
        case created
        case exited
        case dead
        case unknown
    }

    package let id: String
    package let name: String
    package let image: String
    package let state: State
    package let status: String
    package let ports: String

    package var shortID: String { String(id.prefix(12)) }
}

package struct ContainerLogLine: Hashable, Sendable {
    package let date: String?
    package let text: String
}

package struct ContainerInventory: Hashable, Identifiable, Sendable {
    package let engine: ContainerEngine
    package let containers: [Container]?

    package var id: ContainerEngine { engine }
}

extension ContainerService {
    private static let answerDelay = Duration.seconds(20)
    private static let maximumLogSize = 16 << 20
    package static let maximumLogLines = 500

    package func containers() async -> ContainerInventory? {
        guard let command = command(["ps", "--all", "--no-trunc", "--format", "json"], timeout: Self.answerDelay) else { return nil }
        let result = try? await runner.run(command)
        return ContainerInventory(engine: engine, containers: result?.status == 0 ? result.map { Self.parseContainers($0.output) } : nil)
    }

    package func logs(of container: Container) async throws -> [ContainerLogLine] {
        guard container.id.wholeMatch(of: #/[0-9a-f]{12,64}/#) != nil,
              let command = command(["logs", "--timestamps", "--tail", "\(Self.maximumLogLines)", container.id], timeout: Self.answerDelay)
        else { throw ContainerError.logsUnavailable(engine) }
        let result = try await runner.run(command, maximumOutput: Self.maximumLogSize)
        guard result.status == 0 else { throw ContainerError.logsUnavailable(engine) }
        return Self.parseLogs(output: result.output, error: result.error)
    }

    static func parseContainers(_ data: Data) -> [Container] {
        let decoder = JSONDecoder()
        let records = (try? decoder.decode([JSONValue].self, from: data))
            ?? data.split(separator: UInt8(ascii: "\n")).compactMap { try? decoder.decode(JSONValue.self, from: Data($0)) }
        return records.compactMap(container).sorted {
            let ranks = [$0, $1].map { $0.state == .running ? 0 : 1 }
            return ranks[0] == ranks[1] ? $0.name.localizedStandardCompare($1.name) == .orderedAscending : ranks[0] < ranks[1]
        }
    }

    static func parseLogs(output: Data, error: Data) -> [ContainerLogLine] {
        let lines = lines(in: output) + lines(in: error)
        return lines.enumerated().sorted { ($0.element.date ?? "", $0.offset) < ($1.element.date ?? "", $1.offset) }.map(\.element)
    }

    private static func lines(in data: Data) -> [ContainerLogLine] {
        var buffer = LineBuffer()
        return (buffer.append(data) + [buffer.flush()].compactMap { $0 }).map { line in
            let match = line.prefixMatch(of: #/(\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}\S*) ?/#)
            let text = match.map { String(line[$0.range.upperBound...]) } ?? line
            return ContainerLogLine(date: match.map { String($0.1) }, text: LogRedactor.maskingSecrets(in: text))
        }
    }

    private static func container(from record: JSONValue) -> Container? {
        guard let id = (record["ID"] ?? record["Id"])?.string else { return nil }
        let names = record["Names"]?.strings ?? []
        return Container(
            id: id,
            name: names.first ?? String(id.prefix(12)),
            image: record["Image"]?.string ?? "",
            state: record["State"]?.string.flatMap { Container.State(rawValue: $0.lowercased()) } ?? .unknown,
            status: record["Status"]?.string ?? "",
            ports: ports(in: record["Ports"])
        )
    }

    private static func ports(in value: JSONValue?) -> String {
        guard let value else { return "" }
        if let text = value.string { return text }
        return value.elements.compactMap { port in
            guard let container = port["container_port"]?.integer else { return nil }
            let transport = port["protocol"]?.string ?? "tcp"
            guard let host = port["host_port"]?.integer, host > 0 else { return "\(container)/\(transport)" }
            let address = port["host_ip"]?.string.flatMap { $0.isEmpty ? nil : $0 } ?? "0.0.0.0"
            return "\(address):\(host)->\(container)/\(transport)"
        }
        .joined(separator: ", ")
    }
}
