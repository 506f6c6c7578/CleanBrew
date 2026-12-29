import Foundation

extension ProcessActivity {
    package var usageLabel: String { (processorUsage / 100).formatted(.percent.precision(.fractionLength(1))) }
    package var writesLabel: String? { writesPerSecond.map { $0.formatted(.byteCount(style: .file, spellsOutZero: false)) + "/s" } }
}

extension BatteryStatus {
    package var chargeLabel: String { (Double(charge) / 100).formatted(.percent) }
    package var healthLabel: String { health.formatted(.percent.precision(.fractionLength(0))) }
    package var capacityLabel: String { "\(maximumCapacity.formatted()) / \(designCapacity.formatted()) mAh" }
    package var powerLabel: String { Measurement(value: power, unit: UnitPower.watts).formatted(.measurement(width: .abbreviated, usage: .asProvided, numberFormatStyle: .number.precision(.fractionLength(1)))) }

    package var temperatureLabel: String? {
        temperature.map {
            Measurement(value: $0, unit: UnitTemperature.celsius).formatted(.measurement(width: .abbreviated, numberFormatStyle: .number.precision(.fractionLength(0))))
        }
    }
}

extension SleepBlocker.Effect {
    package var label: LocalizedStringResource {
        switch self {
        case .system: "Empêche la mise en veille"
        case .display: "Garde l'écran allumé"
        }
    }
}

extension DiskNode {
    package var displayName: String {
        switch kind {
        case .folder, .file, .locked: name.isEmpty ? id : name
        case let .remainder(count): String(localized: "\(count) autres éléments")
        }
    }
}

extension WorkProgress.Snapshot {
    package var detail: String {
        switch (unit, total) {
        case (.files, _) where completed > 0: String(localized: "\(completed) fichiers analysés")
        case (.files, _), (_, nil): String(localized: "Préparation...")
        case let (.items, total?): String(localized: "\(completed.formatted()) sur \(total.formatted())")
        case let (.bytes, total?): String(localized: "\(completed.formatted(.byteCount(style: .file))) sur \(total.formatted(.byteCount(style: .file)))")
        }
    }
}

extension PathEntry.Status {
    package var label: LocalizedStringResource {
        switch self {
        case .valid: "Valide"
        case .missing: "Introuvable"
        case .optional: "Facultatif, géré par macOS"
        case .notDirectory: "N'est pas un dossier"
        case .relative: "Chemin relatif"
        case .duplicate: "En double"
        }
    }
}

extension SSHKey.Concern {
    package var label: LocalizedStringResource {
        switch self {
        case .readableByOthers: "Accessible à d'autres utilisateurs"
        case .weakAlgorithm: "Algorithme trop faible"
        }
    }
}

extension KeychainCertificate.Validity {
    package var label: LocalizedStringResource {
        switch self {
        case .expired: "Expiré"
        case .expiringSoon: "Expire bientôt"
        case .valid: "Valide"
        }
    }
}

extension MetadataReport.Finding {
    package var label: LocalizedStringResource {
        switch self {
        case .location: "Position GPS"
        case .date: "Dates"
        case .device: "Appareil"
        case .software: "Logiciel"
        case .author: "Auteur"
        case .description: "Titre ou description"
        case .previousVersions: "Versions précédentes"
        case .other: "Autres détails"
        }
    }
}

extension ProtectionCheck.Kind {
    package var title: LocalizedStringResource {
        switch self {
        case .diskEncryption: "Chiffrement du disque"
        case .systemIntegrity: "Intégrité du système"
        case .applicationControl: "Contrôle des applications"
        case .malwareProtection: "Protection contre les logiciels malveillants"
        case .firewall: "Coupe-feu"
        case .screenLock: "Verrouillage de l'écran"
        case .automaticLogin: "Ouverture de session"
        case .systemUpdates: "Mises à jour de macOS"
        case .securityFixes: "Correctifs de sécurité"
        case .remoteAccess: "Partage et accès à distance"
        case .backup: "Sauvegarde Time Machine"
        }
    }

    package var settingsURL: URL? {
        let pane = switch self {
        case .diskEncryption: "com.apple.settings.PrivacySecurity.extension?FileVault"
        case .applicationControl: "com.apple.settings.PrivacySecurity.extension?Security"
        case .firewall: "com.apple.Network-Settings.extension?Firewall"
        case .screenLock: "com.apple.Lock-Screen-Settings.extension"
        case .automaticLogin: "com.apple.Users-Groups-Settings.extension"
        case .systemUpdates, .securityFixes: "com.apple.Software-Update-Settings.extension"
        case .remoteAccess: "com.apple.Sharing-Settings.extension"
        case .backup: "com.apple.Time-Machine-Settings.extension"
        case .systemIntegrity, .malwareProtection: ""
        }
        return pane.isEmpty ? nil : URL(string: "x-apple.systempreferences:" + pane)
    }
}

extension ProtectionCheck.Kind {
    package var documentationURL: URL? {
        let page = switch self {
        case .diskEncryption: "guide/mac-help/protect-data-on-your-mac-with-filevault-mh11785/mac"
        case .systemIntegrity: "102149"
        case .applicationControl: "guide/security/gatekeeper-and-runtime-protection-sec5599b66df/web"
        case .malwareProtection: "guide/security/protecting-against-malware-sec469d47bd8/web"
        case .firewall: "guide/mac-help/block-connections-to-your-mac-with-a-firewall-mh34041/mac"
        case .screenLock: "guide/mac-help/require-a-password-after-waking-your-mac-mchlp2270/mac"
        case .automaticLogin: "102316"
        case .systemUpdates: "108382"
        case .securityFixes: "101591"
        case .remoteAccess: "guide/mac-help/change-sharing-settings-mchl26e04309/mac"
        case .backup: "104984"
        }
        return URL(string: "https://support.apple.com/" + page)
    }
}

extension AppSignature.Trust {
    package var label: LocalizedStringResource {
        switch self {
        case .invalid: "Signature invalide"
        case .unsigned: "Sans signature"
        case .unidentified: "Développeur non identifié"
        case .developerID: "Notarisation non confirmée"
        case .notarized: "Notariée"
        case .appStore: "App Store"
        case .apple: "Apple"
        }
    }

    package var explanation: LocalizedStringResource {
        switch self {
        case .invalid: "L'app ne correspond plus à sa signature. Réinstallez-la depuis sa source officielle."
        case .unsigned: "Rien ne permet de savoir qui a publié cette app."
        case .unidentified: "Signée sans certificat de développeur reconnu par Apple."
        case .developerID: "Développeur identifié par Apple, mais aucune preuve de notarisation n'est présente sur ce Mac."
        case .notarized: "Développeur identifié et app analysée par Apple."
        case .appStore: "Vérifiée et distribuée par l'App Store."
        case .apple: "Publiée par Apple."
        }
    }
}

extension QuarantineRecord {
    package var origin: String {
        let source = agent.map { String(localized: "Téléchargée par \($0)") } ?? String(localized: "Source inconnue")
        return [source, date?.formatted(date: .abbreviated, time: .shortened)].compactMap { $0 }.joined(separator: " · ")
    }
}

extension StorageBreakdown.Category {
    package var title: LocalizedStringResource {
        switch self {
        case .applications: "Applications"
        case .personalFiles: "Vos fichiers"
        case .applicationData: "Données des applications"
        case .otherFolders: "Autres dossiers personnels"
        case .remainder: "macOS et le reste"
        }
    }
}

extension ProtectionCheck.Level {
    package var label: LocalizedStringResource {
        switch self {
        case .critical: "À corriger"
        case .attention: "À surveiller"
        case .unknown: "État inconnu"
        case .information: "Pour information"
        case .safe: "Protégé"
        }
    }
}

extension SoftwareArchitecture.Kind {
    package var label: LocalizedStringResource {
        switch self {
        case .application: "Application"
        case .plugin: "Plugin"
        case .command: "Commande"
        case .helper: "Programme d'arrière-plan"
        }
    }
}

extension SoftwareArchitecture.Support {
    package var label: LocalizedStringResource {
        switch self {
        case .obsolete: "Ne s'ouvre plus"
        case .intel: "Intel, avec Rosetta"
        case .universal: "Universelle"
        case .native: "Apple Silicon"
        }
    }
}

extension CrashReport.Cause {
    package var label: LocalizedStringResource {
        switch self {
        case .memoryAccess: "Accès mémoire interdit"
        case .internalError: "Erreur interne"
        case .resourceLimit: "Trop de ressources utilisées"
        case .missingLibrary: "Composant manquant"
        case .invalidSignature: "Signature refusée par macOS"
        case .stopped: "Arrêt après une erreur"
        case .unknown: "Cause inconnue"
        }
    }
}

extension BackupFolder.Status {
    package var label: LocalizedStringResource {
        switch self {
        case .included: "Sauvegardé"
        case .excluded: "Exclu"
        case .excludedByMacOS: "Déjà exclu par macOS"
        }
    }
}

extension Repository {
    package var details: [String] {
        if let problem { return [String(localized: problem.label)] }
        return [
            changedFiles > 0 ? String(localized: "\(changedFiles) fichiers modifiés") : nil,
            untrackedFiles > 0 ? String(localized: "\(untrackedFiles) nouveaux fichiers") : nil,
            unpushedCommits > 0 ? String(localized: "\(unpushedCommits) commits non envoyés") : nil,
            stashes > 0 ? String(localized: "\(stashes) remises de côté") : nil,
        ].compactMap { $0 }
    }
}

extension Repository.Problem {
    package var label: LocalizedStringResource {
        switch self {
        case .customCommands: "Non analysé : ce dépôt lance ses propres commandes"
        case .unreadable: "Git n'a pas pu lire ce dépôt"
        }
    }
}

extension ReviewFinding.Severity {
    package var label: LocalizedStringResource {
        switch self {
        case .critical: "À corriger"
        case .attention: "À surveiller"
        case .information: "Pour information"
        }
    }
}

extension Container.State {
    package var label: LocalizedStringResource {
        switch self {
        case .running: "En cours"
        case .paused: "En pause"
        case .restarting: "Redémarre"
        case .created: "Jamais démarré"
        case .exited: "Arrêté"
        case .dead: "Bloqué"
        case .unknown: "État inconnu"
        }
    }
}

extension DNSReply.Status {
    package var label: LocalizedStringResource {
        switch self {
        case .resolved: "Trouvé"
        case .noAddress: "Aucune adresse"
        case .unknownDomain: "Domaine inconnu"
        case .refused: "Refusé"
        case .failed: "Erreur du serveur"
        case .unanswered: "Aucune réponse"
        }
    }
}

extension DNSReply {
    package var durationLabel: String? {
        duration.map { "\((Int($0 / .milliseconds(1))).formatted()) ms" }
    }
}
