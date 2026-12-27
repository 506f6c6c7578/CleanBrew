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
        case .date: "Date de prise de vue"
        case .device: "Appareil"
        case .author: "Auteur"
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
