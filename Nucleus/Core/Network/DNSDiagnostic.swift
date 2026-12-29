import Foundation
import SystemConfiguration

package struct DNSReply: Hashable, Sendable {
    package enum Status: Hashable, Sendable {
        case resolved
        case noAddress
        case unknownDomain
        case refused
        case failed
        case unanswered
    }

    package let status: Status
    package let addresses: [String]
    package let duration: Duration?
}

package struct DNSServerReply: Identifiable, Hashable, Sendable {
    package let server: String
    package let reply: DNSReply

    package var id: String { server }
}

package struct DNSReport: Hashable, Sendable {
    package let domain: String
    package let system: DNSReply
    package let servers: [DNSServerReply]
}

package enum DNSError: DescribedError, Sendable {
    case invalidDomain

    package var message: LocalizedStringResource { "Indiquez un nom de domaine, par exemple exemple.fr" }
}

package struct DNSDiagnostic: Sendable {
    private static let queue = DispatchQueue(label: "Nucleus.DNSDiagnostic", attributes: .concurrent)
    private static let dig = URL(filePath: "/usr/bin/dig")
    private static let systemTimeout: TimeInterval = 10
    private static let serverTimeout = 3

    private let runner: any CommandRunning
    private let servers: [String]
    private let resolve: @Sendable (String) async -> DNSReply

    package init() {
        self.init(runner: ProcessRunner(), servers: Self.configuredServers(), resolve: Self.systemReply)
    }

    init(runner: any CommandRunning, servers: [String], resolve: @escaping @Sendable (String) async -> DNSReply) {
        self.runner = runner
        self.servers = servers
        self.resolve = resolve
    }

    package static func configuredServers() -> [String] {
        let value = SCDynamicStoreCopyValue(nil, "State:/Network/Global/DNS" as CFString) as? [String: Any]
        let servers = value?["ServerAddresses"] as? [String] ?? []
        return servers.filter(isAddress).reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
    }

    package static func domain(from input: String) throws(DNSError) -> String {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let address = text.contains("://") ? text : "https://" + text
        guard let host = URLComponents(string: address)?.encodedHost?.lowercased() else { throw .invalidDomain }
        let name = host.hasSuffix(".") ? String(host.dropLast()) : host
        let label = #/[a-z0-9_]([a-z0-9_\-]{0,61}[a-z0-9_])?/#
        let labels = name.split(separator: ".", omittingEmptySubsequences: false)
        guard name.count <= 253, labels.count > 1, labels.allSatisfy({ $0.wholeMatch(of: label) != nil }), !isAddress(name) else { throw .invalidDomain }
        return name
    }

    package func report(for input: String) async throws -> DNSReport {
        let domain = try Self.domain(from: input)
        async let system = resolve(domain)
        let replies = await servers.concurrentCompactMap { server in DNSServerReply(server: server, reply: await reply(from: server, for: domain)) }
        return DNSReport(domain: domain, system: await system, servers: replies)
    }

    private func reply(from server: String, for domain: String) async -> DNSReply {
        async let v4 = answer(from: server, for: domain, type: "A")
        async let v6 = answer(from: server, for: domain, type: "AAAA")
        return Self.merge(await v4, await v6)
    }

    private func answer(from server: String, for domain: String, type: String) async -> DNSReply {
        let options = ["+noall", "+comments", "+answer", "+stats", "+tries=1", "+time=\(Self.serverTimeout)"]
        let command = Command(
            executable: Self.dig, arguments: ["@\(server)", "-q", "\(domain).", "-t", type] + options, timeout: .seconds(Self.serverTimeout * 2)
        )
        guard let result = try? await runner.run(command), result.status == 0 else { return DNSReply(status: .unanswered, addresses: [], duration: nil) }
        return Self.parse(result.outputText)
    }

    static func merge(_ first: DNSReply, _ second: DNSReply) -> DNSReply {
        let addresses = first.addresses + second.addresses
        let durations = [first.duration, second.duration].compactMap { $0 }
        let status: DNSReply.Status = if !addresses.isEmpty { .resolved } else { first.status == .unanswered ? second.status : first.status }
        return DNSReply(status: status, addresses: addresses, duration: durations.max())
    }

    static func parse(_ output: String) -> DNSReply {
        guard let code = output.firstMatch(of: #/status: ([A-Z]+)/#)?.1 else { return DNSReply(status: .unanswered, addresses: [], duration: nil) }
        let addresses = output.split(separator: "\n").compactMap { line -> String? in
            let fields = line.split(whereSeparator: \.isWhitespace)
            guard !line.hasPrefix(";"), fields.count == 5, ["A", "AAAA"].contains(fields[3]), isAddress(String(fields[4])) else { return nil }
            return String(fields[4])
        }
        let status: DNSReply.Status = switch code {
        case "NOERROR": addresses.isEmpty ? .noAddress : .resolved
        case "NXDOMAIN": .unknownDomain
        case "REFUSED": .refused
        default: .failed
        }
        let duration = output.firstMatch(of: #/Query time: (\d+) msec/#).flatMap { Int($0.1) }.map(Duration.milliseconds)
        return DNSReply(status: status, addresses: addresses, duration: duration)
    }

    private static func systemReply(for domain: String) async -> DNSReply {
        let replies = AsyncStream<DNSReply> { continuation in
            queue.async {
                continuation.yield(lookUp(domain))
                continuation.finish()
            }
            queue.asyncAfter(deadline: .now() + systemTimeout) { continuation.finish() }
        }
        return await replies.first { _ in true } ?? DNSReply(status: .unanswered, addresses: [], duration: nil)
    }

    private static func lookUp(_ domain: String) -> DNSReply {
        var hints = addrinfo()
        hints.ai_socktype = SOCK_STREAM
        var list: UnsafeMutablePointer<addrinfo>?
        let clock = ContinuousClock()
        let start = clock.now
        let code = getaddrinfo(domain, nil, &hints, &list)
        let duration = clock.now - start
        defer { if let list { freeaddrinfo(list) } }
        guard code == 0 else {
            let status: DNSReply.Status = [EAI_NONAME, EAI_NODATA].contains(code) ? .unknownDomain : .failed
            return DNSReply(status: status, addresses: [], duration: duration)
        }
        let addresses = sequence(first: list) { $0?.pointee.ai_next }.prefix { $0 != nil }.compactMap { $0.flatMap(numericAddress) }
        return DNSReply(status: .resolved, addresses: addresses, duration: duration)
    }

    private static func numericAddress(of entry: UnsafeMutablePointer<addrinfo>) -> String? {
        var name = [CChar](repeating: 0, count: Int(NI_MAXHOST))
        guard getnameinfo(entry.pointee.ai_addr, entry.pointee.ai_addrlen, &name, socklen_t(name.count), nil, 0, NI_NUMERICHOST) == 0 else { return nil }
        return name.withUnsafeBytes { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
    }

    private static func isAddress(_ text: String) -> Bool {
        var v4 = in_addr()
        var v6 = in6_addr()
        let address = text.split(separator: "%", maxSplits: 1).first.map(String.init) ?? text
        return inet_pton(AF_INET, address, &v4) == 1 || inet_pton(AF_INET6, address, &v6) == 1
    }
}
