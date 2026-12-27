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
