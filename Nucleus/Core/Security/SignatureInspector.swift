import Foundation
import Security

package struct AppSignature: Hashable, Sendable {
    package enum Trust: Int, Comparable, CaseIterable, Sendable {
        case invalid
        case unsigned
        case unidentified
        case developerID
        case notarized
        case appStore
        case apple

        package static func < (lhs: Self, rhs: Self) -> Bool {
            lhs.rawValue < rhs.rawValue
        }
    }

    package let trust: Trust
    package let authority: String?
    package let teamIdentifier: String?
    package let hasHardenedRuntime: Bool
}

package enum SignatureInspector {
    private static let hardenedRuntimeFlag: UInt32 = 0x10000
    private static let quickCheck: SecCSFlags = [SecCSFlags(rawValue: kSecCSDoNotValidateResources), .noNetworkAccess]
    private static let fullCheck = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSCheckNestedCode | kSecCSStrictValidate)
    private static let requirements: [(trust: AppSignature.Trust, text: String)] = [
        (.apple, "anchor apple"),
        (.appStore, "anchor apple generic and certificate leaf[field.1.2.840.113635.100.6.1.9]"),
        (.notarized, "notarized"),
        (.developerID, "anchor apple generic and certificate 1[field.1.2.840.113635.100.6.2.6] "
            + "and certificate leaf[field.1.2.840.113635.100.6.1.13]"),
    ]

    package static func signature(of url: URL) -> AppSignature {
        guard let code = staticCode(at: url) else {
            return AppSignature(trust: .unsigned, authority: nil, teamIdentifier: nil, hasHardenedRuntime: false)
        }
        let information = signingInformation(of: code)
        let certificates = information[kSecCodeInfoCertificates as String] as? [SecCertificate]
        let flags = information[kSecCodeInfoFlags as String] as? UInt32 ?? 0
        return AppSignature(
            trust: trust(of: code),
            authority: certificates?.first.flatMap { SecCertificateCopySubjectSummary($0) as String? },
            teamIdentifier: information[kSecCodeInfoTeamIdentifier as String] as? String,
            hasHardenedRuntime: flags & hardenedRuntimeFlag != 0
        )
    }

    package static func integrityProblem(of url: URL) -> String? {
        let status = staticCode(at: url).map { SecStaticCodeCheckValidity($0, fullCheck, nil) } ?? errSecCSUnsigned
        guard status != errSecSuccess else { return nil }
        return SecCopyErrorMessageString(status, nil) as String? ?? String(localized: "Erreur \(status)")
    }

    static func staticCode(at url: URL) -> SecStaticCode? {
        var code: SecStaticCode?
        return SecStaticCodeCreateWithPath(url as CFURL, [], &code) == errSecSuccess ? code : nil
    }

    static func signingInformation(of code: SecStaticCode) -> [String: Any] {
        var information: CFDictionary?
        guard SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &information) == errSecSuccess
        else { return [:] }
        return information as? [String: Any] ?? [:]
    }

    private static func trust(of code: SecStaticCode) -> AppSignature.Trust {
        switch SecStaticCodeCheckValidity(code, quickCheck, nil) {
        case errSecSuccess: requirements.first { satisfies(code, $0.text) }?.trust ?? .unidentified
        case errSecCSUnsigned: .unsigned
        default: .invalid
        }
    }

    private static func satisfies(_ code: SecStaticCode, _ text: String) -> Bool {
        var requirement: SecRequirement?
        guard SecRequirementCreateWithString(text as CFString, [], &requirement) == errSecSuccess, let requirement else { return false }
        return SecStaticCodeCheckValidity(code, quickCheck, requirement) == errSecSuccess
    }
}
