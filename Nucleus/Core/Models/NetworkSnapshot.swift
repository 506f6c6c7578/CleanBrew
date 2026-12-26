import Foundation

package struct ListeningPort: Identifiable, Hashable, Sendable {
    package struct ID: Hashable, Sendable {
        let number: UInt16
        let transport: NetworkTransport
        let pid: pid_t
    }

    package let number: UInt16
    package let transport: NetworkTransport
    package let hosts: [String]
    package let process: RunningProcess

    package var id: ID { ID(number: number, transport: transport, pid: process.pid) }

    package var isReachableFromNetwork: Bool {
        hosts.contains { NetworkEndpoint(host: $0, port: number).reach != .thisMac }
    }
}

package struct RemoteConnection: Identifiable, Hashable, Sendable {
    package struct ID: Hashable, Sendable {
        let endpoint: NetworkEndpoint
        let transport: NetworkTransport
    }

    package let endpoint: NetworkEndpoint
    package let transport: NetworkTransport
    package let count: Int

    package var id: ID { ID(endpoint: endpoint, transport: transport) }
}

package struct ConnectedApplication: Identifiable, Hashable, Sendable {
    package let id: String
    package let name: String
    package let application: URL?
    package let connections: [RemoteConnection]
}

package struct NetworkSnapshot: Sendable {
    package static let empty = NetworkSnapshot(sockets: [])

    package let ports: [ListeningPort]
    package let applications: [ConnectedApplication]

    init(sockets: [NetworkSocket]) {
        ports = Self.ports(among: sockets)
        applications = Self.applications(among: sockets)
    }

    private static func ports(among sockets: [NetworkSocket]) -> [ListeningPort] {
        let listening = sockets.filter(\.isListening).compactMap { socket in
            socket.local.port.map { (id: ListeningPort.ID(number: $0, transport: socket.transport, pid: socket.process.pid), socket: socket) }
        }
        return Dictionary(grouping: listening, by: \.id).compactMap { id, entries in
            entries.first.map { entry in
                ListeningPort(
                    number: id.number,
                    transport: id.transport,
                    hosts: Set(entries.map(\.socket.local.host)).sorted(),
                    process: entry.socket.process
                )
            }
        }
        .sorted { ($0.number, $0.transport.rawValue, $0.process.pid) < ($1.number, $1.transport.rawValue, $1.process.pid) }
    }

    private static func applications(among sockets: [NetworkSocket]) -> [ConnectedApplication] {
        let connected = sockets.filter(\.isConnectedElsewhere)
        return Dictionary(grouping: connected, by: \.ownerID).compactMap { id, sockets in
            guard let process = sockets.first?.process else { return nil }
            return ConnectedApplication(
                id: id,
                name: process.ownerName,
                application: process.application,
                connections: connections(among: sockets)
            )
        }
        .sorted { ($0.name.lowercased(), $0.id) < ($1.name.lowercased(), $1.id) }
    }

    private static func connections(among sockets: [NetworkSocket]) -> [RemoteConnection] {
        Dictionary(grouping: sockets) { RemoteConnection.ID(endpoint: $0.remote, transport: $0.transport) }
            .map { RemoteConnection(endpoint: $0.endpoint, transport: $0.transport, count: $1.count) }
            .sorted { ($0.endpoint.label, $0.transport.rawValue) < ($1.endpoint.label, $1.transport.rawValue) }
    }
}

struct NetworkSocket: Sendable {
    let process: RunningProcess
    let transport: NetworkTransport
    let local: NetworkEndpoint
    let remote: NetworkEndpoint
    let state: String

    var isListening: Bool {
        switch transport {
        case .tcp: state == "Listen"
        case .udp: remote.isUnspecified
        }
    }

    var isConnectedElsewhere: Bool {
        guard transport == .udp || state == "Established" else { return false }
        return remote.host != NetworkEndpoint.anyHost && remote.port != nil && remote.reach != .thisMac
    }

    var ownerID: String {
        (process.application ?? process.executable)?.path ?? process.name
    }
}
