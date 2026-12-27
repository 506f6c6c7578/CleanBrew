import Foundation

package enum HostNameResolver {
    private static let queue = DispatchQueue(label: "Nucleus.HostNameResolver", attributes: .concurrent)
    private static let concurrentLookups = 8

    package static func resolve(_ hosts: [String], onResult: @escaping @Sendable (String, String?) async -> Void) async {
        _ = await hosts.concurrentCompactMap(limit: concurrentLookups) { host -> Never? in
            guard !Task.isCancelled else { return nil }
            await onResult(host, name(of: host))
            return nil
        }
    }

    private static func name(of host: String) async -> String? {
        await withCheckedContinuation { continuation in
            queue.async { continuation.resume(returning: lookUp(host)) }
        }
    }

    private static func lookUp(_ host: String) -> String? {
        var hints = addrinfo()
        hints.ai_flags = AI_NUMERICHOST
        var addresses: UnsafeMutablePointer<addrinfo>?
        guard getaddrinfo(host, nil, &hints, &addresses) == 0, let address = addresses else { return nil }
        defer { freeaddrinfo(address) }
        var name = [CChar](repeating: 0, count: Int(NI_MAXHOST))
        guard getnameinfo(
            address.pointee.ai_addr, address.pointee.ai_addrlen, &name, socklen_t(name.count), nil, 0, NI_NAMEREQD
        ) == 0 else { return nil }
        return name.withUnsafeBytes { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
    }
}
