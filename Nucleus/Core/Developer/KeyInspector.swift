import Foundation
import Security

package struct SSHKey: Identifiable, Hashable, Sendable {
    package enum Concern: Hashable, Sendable {
        case readableByOthers
        case weakAlgorithm
    }

    package let url: URL
    package let type: String
    package let bits: Int
    package let fingerprint: String
    package let comment: String
    package let creationDate: Date?
    package let hasPrivateKey: Bool
    package let isInAgent: Bool
    package let isReadableByOthers: Bool

    package var id: String { url.path }

    package var concerns: [Concern] {
        let isWeak = type == "DSA" || type == "RSA" && bits < 2048
        return (hasPrivateKey && isReadableByOthers ? [.readableByOthers] : []) + (isWeak ? [.weakAlgorithm] : [])
    }
}

package struct SSHKeyInspector: Sendable {
    struct Description: Equatable {
        let bits: Int
        let fingerprint: String
        let comment: String
        let type: String
    }

    private static let keygen = URL(filePath: "/usr/bin/ssh-keygen")
    private static let agentClient = URL(filePath: "/usr/bin/ssh-add")
    private static let agentVariable = "SSH_AUTH_SOCK"
    private static let headerLength = 64

    private let layout: FileSystemLayout
    private let runner: any CommandRunning

    package init(layout: FileSystemLayout = .system, runner: any CommandRunning = ProcessRunner()) {
        self.layout = layout
        self.runner = runner
    }

    package func keys() async -> [SSHKey] {
        let agent = await agentFingerprints()
        let files = FileInspector.children(of: layout.home.appending(path: ".ssh"))
        let privateKeys = files.filter(Self.isPrivateKey)
        let names = Set(privateKeys.map(\.lastPathComponent))
        let publicKeys = files.filter { $0.pathExtension == "pub" && !names.contains($0.deletingPathExtension().lastPathComponent) }
        return await (privateKeys + publicKeys).concurrentCompactMap { url in
            guard let description = await description(of: url) else { return nil }
            let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
            let permissions = (attributes?[.posixPermissions] as? NSNumber)?.intValue ?? 0
            return SSHKey(
                url: url,
                type: description.type,
                bits: description.bits,
                fingerprint: description.fingerprint,
                comment: description.comment,
                creationDate: attributes?[.creationDate] as? Date,
                hasPrivateKey: names.contains(url.lastPathComponent),
                isInAgent: agent.contains(description.fingerprint),
                isReadableByOthers: permissions & 0o077 != 0
            )
        }
        .sorted { $0.url.lastPathComponent.localizedStandardCompare($1.url.lastPathComponent) == .orderedAscending }
    }

    static func parse(_ output: String) -> [Description] {
        output.split(separator: "\n").compactMap { line in
            guard let match = line.wholeMatch(of: #/(\d+) (\S+) ?(.*) \(([^()]+)\)/#), let bits = Int(match.1) else { return nil }
            return Description(bits: bits, fingerprint: String(match.2), comment: decode(match.3), type: String(match.4))
        }
    }

    private static func decode(_ comment: Substring) -> String {
        var bytes: [UInt8] = []
        var rest = comment.utf8[...]
        while let byte = rest.first {
            let digits = rest.dropFirst().prefix(3)
            if byte == UInt8(ascii: "\\"), digits.count == 3, let decoded = UInt8(String(decoding: digits, as: UTF8.self), radix: 8) {
                bytes.append(decoded)
                rest = rest.dropFirst(4)
            } else {
                bytes.append(byte)
                rest = rest.dropFirst()
            }
        }
        return String(decoding: bytes, as: UTF8.self)
    }

    private static func isPrivateKey(_ url: URL) -> Bool {
        guard FileInspector.kind(of: url.path) == .regularFile, let handle = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? handle.close() }
        let header = String(decoding: (try? handle.read(upToCount: headerLength)) ?? Data(), as: UTF8.self)
        return header.firstMatch(of: #/^-----BEGIN [A-Z ]*PRIVATE KEY-----/#) != nil
    }

    private func description(of url: URL) async -> Description? {
        let command = Command(executable: Self.keygen, arguments: ["-l", "-f", url.path], timeout: .seconds(10))
        return (try? await runner.run(command)).flatMap { Self.parse($0.outputText).first }
    }

    private func agentFingerprints() async -> Set<String> {
        guard let socket = ProcessInfo.processInfo.environment[Self.agentVariable] else { return [] }
        let command = Command(executable: Self.agentClient, arguments: ["-l"], environment: [Self.agentVariable: socket], timeout: .seconds(10))
        let output = (try? await runner.run(command))?.outputText ?? ""
        return Set(Self.parse(output).map(\.fingerprint))
    }
}

package struct KeychainCertificate: Identifiable, Hashable, Sendable {
    package enum Validity: Int, Sendable {
        case expired
        case expiringSoon
        case valid
    }

    private static let warningPeriod: TimeInterval = 30 * 86400

    package let id: Data
    package let name: String
    package let issuer: String?
    package let expirationDate: Date

    package func validity(at date: Date = .now) -> Validity {
        if expirationDate <= date { return .expired }
        return expirationDate.timeIntervalSince(date) <= Self.warningPeriod ? .expiringSoon : .valid
    }
}

package enum CertificateInspectorError: DescribedError, Sendable {
    case unavailable

    package var message: LocalizedStringResource { "Le Trousseau n'a pas fourni la liste des certificats" }
}

package enum CertificateInspector {
    package static func certificates() throws -> [KeychainCertificate] {
        let query: [CFString: Any] = [kSecClass: kSecClassCertificate, kSecMatchLimit: kSecMatchLimitAll, kSecReturnRef: true]
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return [] }
        guard status == errSecSuccess, let certificates = result as? [SecCertificate] else { throw CertificateInspectorError.unavailable }
        return certificates.compactMap(certificate).sorted { $0.expirationDate < $1.expirationDate }
    }

    static func certificate(_ certificate: SecCertificate) -> KeychainCertificate? {
        let keys = [kSecOIDX509V1ValidityNotAfter, kSecOIDX509V1IssuerName] as CFArray
        guard let values = SecCertificateCopyValues(certificate, keys, nil) as? [CFString: [CFString: Any]],
              let expiration = values[kSecOIDX509V1ValidityNotAfter]?[kSecPropertyKeyValue] as? NSNumber
        else { return nil }
        let issuer = values[kSecOIDX509V1IssuerName]?[kSecPropertyKeyValue] as? [[CFString: Any]]
        let commonName = issuer?.first { $0[kSecPropertyKeyLabel] as? String == kSecOIDCommonName as String }
        return KeychainCertificate(
            id: SecCertificateCopyData(certificate) as Data,
            name: SecCertificateCopySubjectSummary(certificate) as String? ?? "",
            issuer: commonName?[kSecPropertyKeyValue] as? String,
            expirationDate: Date(timeIntervalSinceReferenceDate: expiration.doubleValue)
        )
    }
}
