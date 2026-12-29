import Foundation

package struct ApplicationTrust: Sendable {
    package let app: InstalledApp
    package let signature: AppSignature
    package let quarantine: QuarantineRecord?
    package let permissions: [PrivacyPermission]?
    package let hiddenPermissions: [PrivacyPermission]
    package let date: Date

    package static func inspect(
        _ app: InstalledApp, privacy: PrivacyAuditService = PrivacyAuditService(), at date: Date = .now
    ) async -> ApplicationTrust {
        let url = app.identity.bundleURL
        let audit = try? await privacy.audit()
        return ApplicationTrust(
            app: app,
            signature: SignatureInspector.signature(of: url),
            quarantine: QuarantineRecord(url: url),
            permissions: audit?.permissions(ofApplicationAt: url),
            hiddenPermissions: PrivacyPermission.allCases.filter { audit?.hiddenPermissions.contains($0) == true },
            date: date
        )
    }
}

extension PrivacyAudit {
    func permissions(ofApplicationAt url: URL) -> [PrivacyPermission] {
        let granted = Set(grants.filter { $0.location?.path == url.path }.map(\.permission))
        return PrivacyPermission.allCases.filter(granted.contains)
    }
}
