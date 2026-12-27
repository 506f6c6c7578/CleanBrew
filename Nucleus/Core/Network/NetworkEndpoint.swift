import Foundation
import Network

package enum NetworkTransport: String, Sendable {
    case tcp = "TCP"
    case udp = "UDP"
}

package struct NetworkEndpoint: Hashable, Sendable {
    package enum Reach: Sendable {
        case thisMac
        case localNetwork
        case internet
    }

    package static let anyHost = "*"

    package let host: String
    package let port: UInt16?

    package var isUnspecified: Bool { host == Self.anyHost && port == nil }

    package var label: String {
        guard let port else { return host }
        return host.contains(":") ? "[\(host)]:\(port)" : "\(host):\(port)"
    }

    package var reach: Reach {
        if let address = IPv4Address(host) { return Self.reach(of: address) }
        guard let address = IPv6Address(host) else { return .internet }
        if let mapped = address.asIPv4 { return Self.reach(of: mapped) }
        if address.isLoopback { return .thisMac }
        return address.isLinkLocal || address.isUniqueLocal ? .localNetwork : .internet
    }

    private static func reach(of address: IPv4Address) -> Reach {
        if address.isLoopback { return .thisMac }
        let bytes = Array(address.rawValue)
        return switch (bytes[0], bytes[1]) {
        case (10, _), (172, 16 ... 31), (192, 168), (169, 254), (100, 64 ... 127): .localNetwork
        default: .internet
        }
    }
}
