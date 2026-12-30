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

        package var key: String {
            switch self {
            case let .protection(kind): "protection.\(kind.rawValue)"
            case .diskSpace: "diskSpace"
            case .battery: "battery"
            case .brokenLaunchItems: "brokenLaunchItems"
            case .untrustedLaunchItems: "untrustedLaunchItems"
            case .untrustedApplications: "untrustedApplications"
            case .intelSoftware: "intelSoftware"
            case .crashes: "crashes"
            case .certificates: "certificates"
            case .sshKeys: "sshKeys"
            case .packages: "packages"
            }
        }
    }

    package enum Severity: Int, Codable, Comparable, Sendable {
        case critical
        case attention
        case information

        package static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    package struct Item: Identifiable, Hashable, Sendable {
        package let id: String
        package let name: String
    }

    private static let maximumNames = 4

    package let subject: Subject
    package let severity: Severity
    package let title: String
    package let detail: String
    package let items: [Item]

    package var id: Subject { subject }

    init(_ subject: Subject, _ severity: Severity, _ title: LocalizedStringResource, detail: String) {
        self.subject = subject
        self.severity = severity
        self.title = String(localized: title)
        self.detail = detail
        items = []
    }

    init?(_ subject: Subject, _ severity: Severity, _ title: LocalizedStringResource, items: [Item]) {
        self.init(subject, severity, title: String(localized: title), items: items)
    }

    private init?(_ subject: Subject, _ severity: Severity, title: String, items: [Item]) {
        guard !items.isEmpty else { return nil }
        self.subject = subject
        self.severity = severity
        self.title = title
        self.items = items
        let names = items.map(\.name)
        let hiddenCount = names.count - Self.maximumNames
        let shown = hiddenCount > 1 ? names.prefix(Self.maximumNames) + [String(localized: "\(hiddenCount) autres éléments")] : names[...]
        detail = Array(shown).formatted(.list(type: .and))
    }

    func keeping(_ isIncluded: (Item) -> Bool) -> ReviewFinding? {
        ReviewFinding(subject, severity, title: title, items: items.filter(isIncluded))
    }
}

package struct Review: Hashable, Sendable {
    package let date: Date
    package let findings: [ReviewFinding]
    package let capacity: VolumeCapacity?
    package let battery: BatteryStatus?
    package let protections: [ProtectionCheck]
    package let unread: [ReviewFinding.Subject]

    package var unverified: [String] {
        unread.compactMap { subject in
            switch subject {
            case let .protection(kind): String(localized: kind.title)
            case .certificates: String(localized: "Certificats")
            default: nil
            }
        }
    }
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
            unread: Self.unread(protections, hasReadCertificates: certificates != nil)
        )
    }

    static func unread(_ checks: [ProtectionCheck], hasReadCertificates: Bool) -> [ReviewFinding.Subject] {
        checks.filter { $0.level == .unknown }.map { .protection($0.kind) } + (hasReadCertificates ? [] : [.certificates])
    }

    static func protectionFindings(_ checks: [ProtectionCheck]) -> [ReviewFinding] {
        checks.compactMap(\.finding)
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

    package static func packageFindings(_ inventory: BrewInventory) -> [ReviewFinding] {
        [ReviewFinding(.packages, .information, "Mises à jour Homebrew", items: inventory.outdated.map { .init(id: $0.id, name: $0.name) })].compactMap { $0 }
    }

    private func launchFindings(index: OwnershipIndex) async -> [ReviewFinding] {
        let items = await launchItems.items(safety: safety, index: index)
        return [
            ReviewFinding(.brokenLaunchItems, .attention, "Éléments de démarrage sans programme", items: items.filter(\.isProgramMissing).map(Self.item)),
            ReviewFinding(.untrustedLaunchItems, .attention, "Éléments de démarrage sans éditeur reconnu", items: items.filter(\.hasUntrustedProgram).map(Self.item)),
        ].compactMap { $0 }
    }

    private func signatureFindings(_ applications: [InstalledApp]) async -> [ReviewFinding] {
        let items = await applications.concurrentCompactMap { app -> ReviewFinding.Item? in
            guard SignatureInspector.signature(of: app.identity.bundleURL).trust < .developerID else { return nil }
            return ReviewFinding.Item(id: app.id, name: app.identity.displayName)
        }
        return [ReviewFinding(.untrustedApplications, .attention, "Applications sans éditeur reconnu", items: items)].compactMap { $0 }
    }

    private func architectureFindings(_ applications: [InstalledApp]) async -> [ReviewFinding] {
        let items = await ArchitectureInventory(layout: safety.layout).scan(applications: applications).filter(\.support.needsUpdate)
            .map { ReviewFinding.Item(id: $0.id, name: $0.name) }
        return [ReviewFinding(.intelSoftware, .attention, "Logiciels conçus pour les Mac Intel", items: items)].compactMap { $0 }
    }

    private func crashFindings() async -> [ReviewFinding] {
        let items = await CrashReportService(layout: safety.layout).programs().filter { !$0.isFromMacOS && $0.location != nil && $0.isFrequent() }
            .map { ReviewFinding.Item(id: $0.id, name: $0.name) }
        return [ReviewFinding(.crashes, .attention, "Plantages répétés cette semaine", items: items)].compactMap { $0 }
    }

    private func keyFindings(_ certificates: [KeychainCertificate]) async -> [ReviewFinding] {
        let keys = await SSHKeyInspector(layout: safety.layout).keys().filter { !$0.concerns.isEmpty }
            .map { ReviewFinding.Item(id: $0.id, name: $0.url.lastPathComponent) }
        let expiring = certificates.filter { $0.validity() == .expiringSoon }
            .map { ReviewFinding.Item(id: $0.id.base64EncodedString(), name: $0.name) }
        return [
            ReviewFinding(.sshKeys, .critical, "Clés SSH à protéger", items: keys),
            ReviewFinding(.certificates, .attention, "Certificats bientôt expirés", items: expiring),
        ].compactMap { $0 }
    }

    private static func item(for item: LaunchItem) -> ReviewFinding.Item { ReviewFinding.Item(id: item.id, name: item.label) }
}

extension ProtectionCheck {
    package var finding: ReviewFinding? {
        needsAttention ? ReviewFinding(.protection(kind), level == .critical ? .critical : .attention, kind.title, detail: detail) : nil
    }
}
