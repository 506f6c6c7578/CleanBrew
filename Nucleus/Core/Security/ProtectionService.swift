import Foundation

package struct ProtectionCheck: Identifiable, Hashable, Sendable {
    package enum Kind: String, CaseIterable, Sendable {
        case diskEncryption
        case systemIntegrity
        case applicationControl
        case malwareProtection
        case firewall
        case screenLock
        case automaticLogin
        case systemUpdates
        case securityFixes
        case remoteAccess
        case backup
    }

    package enum Level: Int, Comparable, Sendable {
        case critical
        case attention
        case unknown
        case information
        case safe

        package static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    package let kind: Kind
    package let level: Level
    package let detail: String

    package var id: Kind { kind }
    package var needsAttention: Bool { level <= .attention }

    init(_ kind: Kind, _ level: Level, _ detail: LocalizedStringResource) {
        self.kind = kind
        self.level = level
        self.detail = String(localized: detail)
    }

    static func unknown(_ kind: Kind) -> ProtectionCheck {
        ProtectionCheck(kind, .unknown, "macOS n'a pas donné cette information.")
    }
}

package struct ProtectionService: Sendable {
    private static let answerDelay = Duration.seconds(15)
    private static let maximumLockDelay = 300
    private static let maximumCheckAge: TimeInterval = 30 * 86400
    private static let remoteServices: [(label: String, name: LocalizedStringResource)] = [
        ("com.openssh.sshd", "Session à distance"),
        ("com.apple.screensharing", "Partage d'écran"),
        ("com.apple.smbd", "Partage de fichiers"),
        ("com.apple.RemoteDesktop.agent", "Gestion à distance"),
    ]

    private let layout: FileSystemLayout
    private let runner: any CommandRunning

    package init(layout: FileSystemLayout = .system, runner: any CommandRunning = ProcessRunner()) {
        self.layout = layout
        self.runner = runner
    }

    package func checks(at date: Date = .now, progress: WorkProgress? = nil) async -> [ProtectionCheck] {
        await ProtectionCheck.Kind.allCases.concurrentCompactMap(progress: progress) { await check($0, at: date) }
    }

    private func check(_ kind: ProtectionCheck.Kind, at date: Date) async -> ProtectionCheck {
        switch kind {
        case .diskEncryption: Self.diskEncryption(await output("/usr/bin/fdesetup", "status"))
        case .systemIntegrity: Self.systemIntegrity(await output("/usr/bin/csrutil", "status"))
        case .applicationControl: Self.applicationControl(await output("/usr/sbin/spctl", "--status"))
        case .malwareProtection: malwareProtection()
        case .firewall: Self.firewall(await output("/usr/libexec/ApplicationFirewall/socketfilterfw", "--getglobalstate"))
        case .screenLock: Self.screenLock(await output("/usr/sbin/sysadminctl", "-screenLock", "status"))
        case .automaticLogin: automaticLogin()
        case .systemUpdates: Self.systemUpdates(updatePreferences, at: date)
        case .securityFixes: Self.securityFixes(updatePreferences)
        case .remoteAccess: Self.remoteAccess(await output("/bin/launchctl", "print-disabled", "system"))
        case .backup: Self.backup(await output("/usr/bin/tmutil", "destinationinfo", "-X"))
        }
    }

    static func diskEncryption(_ output: String) -> ProtectionCheck {
        if output.contains("FileVault is On") { return ProtectionCheck(.diskEncryption, .safe, "Vos données sont illisibles sans votre mot de passe.") }
        if output.contains("ncryption in progress") { return ProtectionCheck(.diskEncryption, .information, "Le chiffrement est en cours.") }
        guard output.contains("FileVault is Off") else { return .unknown(.diskEncryption) }
        return ProtectionCheck(.diskEncryption, .critical, "FileVault est désactivé : une personne qui a votre Mac en main peut atteindre vos fichiers sans mot de passe.")
    }

    static func systemIntegrity(_ output: String) -> ProtectionCheck {
        if output.contains("status: enabled") {
            return ProtectionCheck(.systemIntegrity, .safe, "Les fichiers de macOS ne peuvent pas être modifiés, même par un administrateur.")
        }
        guard output.contains("status: disabled") || output.contains("Custom Configuration") else { return .unknown(.systemIntegrity) }
        return ProtectionCheck(.systemIntegrity, .critical, "SIP est désactivé, en partie ou en totalité. Réactivez-le depuis le mode de récupération avec la commande csrutil enable.")
    }

    static func applicationControl(_ output: String) -> ProtectionCheck {
        if output.contains("assessments enabled") {
            return ProtectionCheck(.applicationControl, .safe, "Gatekeeper contrôle les applications téléchargées avant leur première ouverture.")
        }
        guard output.contains("assessments disabled") else { return .unknown(.applicationControl) }
        return ProtectionCheck(.applicationControl, .critical, "Gatekeeper est désactivé : une application téléchargée s'ouvre sans aucun contrôle.")
    }

    static func firewall(_ output: String) -> ProtectionCheck {
        guard let state = output.firstMatch(of: #/State = (\d)/#)?.1 else { return .unknown(.firewall) }
        guard state == "0" else { return ProtectionCheck(.firewall, .safe, "Les connexions entrantes non autorisées sont refusées.") }
        return ProtectionCheck(.firewall, .attention, "Le coupe-feu est désactivé. Activez-le si vous utilisez des réseaux Wi-Fi publics.")
    }

    static func screenLock(_ output: String) -> ProtectionCheck {
        if output.contains("screenLock delay is immediate") {
            return ProtectionCheck(.screenLock, .safe, "Le mot de passe est demandé dès que l'écran s'éteint.")
        }
        if output.contains("screenLock is off") {
            return ProtectionCheck(.screenLock, .critical, "Aucun mot de passe n'est demandé quand l'écran se rallume.")
        }
        guard let seconds = output.firstMatch(of: #/screenLock delay is (\d+) seconds/#).flatMap({ Int($0.1) }) else { return .unknown(.screenLock) }
        let delay = Duration.seconds(seconds).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .wide))
        return ProtectionCheck(
            .screenLock, seconds > maximumLockDelay ? .attention : .safe, "Le mot de passe est demandé \(delay) après l'extinction de l'écran."
        )
    }

    static func systemUpdates(_ preferences: [String: Any]?, at date: Date) -> ProtectionCheck {
        guard let preferences else { return .unknown(.systemUpdates) }
        let pending = (preferences["RecommendedUpdates"] as? [[String: Any]] ?? []).compactMap { update in
            (update["Display Name"] as? String).map { [$0, update["Display Version"] as? String].compactMap { $0 }.joined(separator: " ") }
        }
        guard pending.isEmpty else {
            return ProtectionCheck(.systemUpdates, .attention, "À installer : \(pending.joined(separator: ", ")).")
        }
        guard preferences["AutomaticCheckEnabled"] as? Bool != false else {
            return ProtectionCheck(.systemUpdates, .attention, "macOS ne cherche plus ses mises à jour automatiquement.")
        }
        guard let lastCheck = preferences["LastSuccessfulDate"] as? Date else { return .unknown(.systemUpdates) }
        let day = lastCheck.formatted(date: .long, time: .omitted)
        guard date.timeIntervalSince(lastCheck) <= maximumCheckAge else {
            return ProtectionCheck(.systemUpdates, .attention, "Dernière recherche réussie le \(day).")
        }
        return ProtectionCheck(.systemUpdates, .safe, "Aucune mise à jour en attente. Dernière recherche le \(day).")
    }

    static func securityFixes(_ preferences: [String: Any]?) -> ProtectionCheck {
        guard let preferences else { return .unknown(.securityFixes) }
        guard ["CriticalUpdateInstall", "ConfigDataInstall"].allSatisfy({ preferences[$0] as? Bool != false }) else {
            return ProtectionCheck(.securityFixes, .attention, "macOS n'installe plus seul ses correctifs de sécurité.")
        }
        return ProtectionCheck(.securityFixes, .safe, "macOS installe seul ses correctifs de sécurité.")
    }

    static func remoteAccess(_ output: String) -> ProtectionCheck {
        guard output.contains("disabled services") else { return .unknown(.remoteAccess) }
        let enabled = remoteServices.filter { service in
            output.split(separator: "\n").contains { $0.contains("\"\(service.label)\" => enabled") }
        }
        guard !enabled.isEmpty else { return ProtectionCheck(.remoteAccess, .safe, "Aucun service de partage n'est activé.") }
        let names = enabled.map { String(localized: $0.name) }.joined(separator: ", ")
        return ProtectionCheck(.remoteAccess, .information, "Activé : \(names). Désactivez ce qui ne vous sert pas.")
    }

    static func backup(_ output: String) -> ProtectionCheck {
        guard let values = try? PropertyListSerialization.propertyList(from: Data(output.utf8), format: nil) as? [String: Any] else {
            return .unknown(.backup)
        }
        let names = (values["Destinations"] as? [[String: Any]] ?? []).compactMap { $0["Name"] as? String }
        guard !names.isEmpty else {
            return ProtectionCheck(.backup, .information, "Time Machine n'a aucun disque de sauvegarde. Ignorez ce point si vous sauvegardez autrement.")
        }
        return ProtectionCheck(.backup, .safe, "Time Machine sauvegarde sur \(names.joined(separator: ", ")).")
    }

    private func automaticLogin() -> ProtectionCheck {
        guard let preferences = BundleReader.propertyList(at: layout.sharedLibrary.appending(path: "Preferences/com.apple.loginwindow.plist")) else {
            return .unknown(.automaticLogin)
        }
        guard preferences["autoLoginUser"] != nil else {
            return ProtectionCheck(.automaticLogin, .safe, "Un mot de passe est demandé au démarrage.")
        }
        return ProtectionCheck(.automaticLogin, .attention, "Votre session s'ouvre sans mot de passe au démarrage du Mac.")
    }

    private func malwareProtection() -> ProtectionCheck {
        let bundles = ["private/var/protected/xprotect/XProtect.bundle", "Library/Apple/System/Library/CoreServices/XProtect.bundle"]
            .map { layout.root.appending(path: $0).appending(path: "Contents/Info.plist") }
            .compactMap { url in
                (BundleReader.propertyList(at: url)?["CFBundleShortVersionString"] as? String).map { (version: $0, date: FileInspector.fileStatus(of: url.path)?.modification) }
            }
        guard let newest = bundles.max(by: { $0.version.compare($1.version, options: .numeric) == .orderedAscending }) else {
            return .unknown(.malwareProtection)
        }
        let day = newest.date?.formatted(date: .long, time: .omitted) ?? "—"
        return ProtectionCheck(.malwareProtection, .safe, "XProtect \(newest.version), mis à jour par Apple le \(day).")
    }

    private var updatePreferences: [String: Any]? {
        BundleReader.propertyList(at: layout.sharedLibrary.appending(path: "Preferences/com.apple.SoftwareUpdate.plist"))
    }

    private func output(_ executable: String, _ arguments: String...) async -> String {
        let command = Command(executable: URL(filePath: executable), arguments: arguments, timeout: Self.answerDelay)
        guard let result = try? await runner.run(command) else { return "" }
        return result.outputText + result.errorText
    }
}
