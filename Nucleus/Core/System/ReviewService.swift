import Foundation

package struct ReviewFinding: Identifiable, Hashable, Sendable {
    package enum Subject: Hashable, Sendable {
        case protection(ProtectionCheck.Kind)
        case diskSpace
        case battery
        case brokenLaunchItems
        case untrustedLaunchItems
        case untrustedApplications
        case intelSoftware
        case crashes
        case certificates
        case sshKeys
        case packages
    }

    package enum Severity: Int, Comparable, Sendable {
        case critical
        case attention
        case information

        package static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    private static let maximumNames = 4

    package let subject: Subject
    package let severity: Severity
    package let title: String
    package let detail: String

    package var id: Subject { subject }

    init(_ subject: Subject, _ severity: Severity, _ title: LocalizedStringResource, detail: String) {
        self.subject = subject
        self.severity = severity
        self.title = String(localized: title)
        self.detail = detail
    }

    init?(_ subject: Subject, _ severity: Severity, _ title: LocalizedStringResource, names: [String]) {
        guard !names.isEmpty else { return nil }
        let hiddenCount = names.count - Self.maximumNames
        let shown = hiddenCount > 1 ? names.prefix(Self.maximumNames) + [String(localized: "\(hiddenCount) autres éléments")] : names[...]
        self.init(subject, severity, title, detail: Array(shown).formatted(.list(type: .and)))
    }
}

package struct Review: Hashable, Sendable {
    package let date: Date
    package let findings: [ReviewFinding]
    package let capacity: VolumeCapacity?
    package let battery: BatteryStatus?
    package let protections: [ProtectionCheck]
    package let unverified: [String]
}

package struct ReviewService: Sendable {
    private static let minimumAvailableFraction = 0.1
    private static let healthyBattery = 0.8

    private let safety: SafetyGuard
    private let launchItems: LaunchItemService

    package init(safety: SafetyGuard, launchItems: LaunchItemService = LaunchItemService()) {
        self.safety = safety
        self.launchItems = launchItems
    }

    package func review(catalog: AppCatalog, inventory: BrewInventory, progress: WorkProgress? = nil) async -> Review {
        let capacity = VolumeCapacity.current()
        let battery = BatteryStatus.current()
        let protections = await ProtectionService(layout: safety.layout).checks()
        let certificates = try? CertificateInspector.certificates()
        let reviews: [@Sendable () async -> [ReviewFinding]] = [
            { await launchFindings(index: catalog.index) },
            { await signatureFindings(catalog.applications) },
            { await architectureFindings(catalog.applications) },
            { await crashFindings() },
            { await keyFindings(certificates ?? []) },
        ]
        let findings = await reviews.concurrentCompactMap(progress: progress) { await $0() }.flatMap { $0 }
        return Review(
            date: .now,
            findings: (findings + Self.protectionFindings(protections) + Self.statusFindings(capacity, battery) + Self.packageFindings(inventory))
                .sorted { $0.severity < $1.severity },
            capacity: capacity,
            battery: battery,
            protections: protections,
            unverified: Self.unverified(protections, hasReadCertificates: certificates != nil)
        )
    }

    static func unverified(_ checks: [ProtectionCheck], hasReadCertificates: Bool) -> [String] {
        checks.filter { $0.level == .unknown }.map { String(localized: $0.kind.title) }
            + (hasReadCertificates ? [] : [String(localized: "Certificats")])
    }

    static func protectionFindings(_ checks: [ProtectionCheck]) -> [ReviewFinding] {
        checks.filter(\.needsAttention).map {
            ReviewFinding(.protection($0.kind), $0.level == .critical ? .critical : .attention, $0.kind.title, detail: $0.detail)
        }
    }

    static func statusFindings(_ capacity: VolumeCapacity?, _ battery: BatteryStatus?) -> [ReviewFinding] {
        var findings: [ReviewFinding] = []
        if let capacity, capacity.availableFraction < minimumAvailableFraction {
            let available = capacity.available.formatted(.byteCount(style: .file))
            findings.append(ReviewFinding(.diskSpace, .attention, "Espace disque faible", detail: String(localized: "Il reste \(available).")))
        }
        if let battery, battery.health < healthyBattery {
            findings.append(ReviewFinding(
                .battery, .attention, "Batterie usée", detail: String(localized: "Elle garde \(battery.healthLabel) de sa capacité d'origine.")
            ))
        }
        return findings
    }

    static func packageFindings(_ inventory: BrewInventory) -> [ReviewFinding] {
        [ReviewFinding(.packages, .information, "Mises à jour Homebrew", names: inventory.outdated.map(\.name))].compactMap { $0 }
    }

    private func launchFindings(index: OwnershipIndex) async -> [ReviewFinding] {
        let items = await launchItems.items(safety: safety, index: index)
        return [
            ReviewFinding(.brokenLaunchItems, .attention, "Éléments de démarrage sans programme", names: items.filter(\.isProgramMissing).map(\.label)),
            ReviewFinding(.untrustedLaunchItems, .attention, "Éléments de démarrage sans éditeur reconnu", names: items.filter(\.hasUntrustedProgram).map(\.label)),
        ].compactMap { $0 }
    }

    private func signatureFindings(_ applications: [InstalledApp]) async -> [ReviewFinding] {
        let names = await applications.concurrentCompactMap { app in
            SignatureInspector.signature(of: app.identity.bundleURL).trust < .developerID ? app.identity.displayName : nil
        }
        return [ReviewFinding(.untrustedApplications, .attention, "Applications sans éditeur reconnu", names: names)].compactMap { $0 }
    }

    private func architectureFindings(_ applications: [InstalledApp]) async -> [ReviewFinding] {
        let names = await ArchitectureInventory(layout: safety.layout).scan(applications: applications).filter(\.support.needsUpdate).map(\.name)
        return [ReviewFinding(.intelSoftware, .attention, "Logiciels conçus pour les Mac Intel", names: names)].compactMap { $0 }
    }

    private func crashFindings() async -> [ReviewFinding] {
        let names = await CrashReportService(layout: safety.layout).programs().filter { !$0.isFromMacOS && $0.location != nil && $0.isFrequent() }.map(\.name)
        return [ReviewFinding(.crashes, .attention, "Plantages répétés cette semaine", names: names)].compactMap { $0 }
    }

    private func keyFindings(_ certificates: [KeychainCertificate]) async -> [ReviewFinding] {
        let keys = await SSHKeyInspector(layout: safety.layout).keys().filter { !$0.concerns.isEmpty }.map(\.url.lastPathComponent)
        return [
            ReviewFinding(.sshKeys, .critical, "Clés SSH à protéger", names: keys),
            ReviewFinding(.certificates, .attention, "Certificats bientôt expirés", names: certificates.filter { $0.validity() == .expiringSoon }.map(\.name)),
        ].compactMap { $0 }
    }
}
