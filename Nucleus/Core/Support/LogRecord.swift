import Foundation

package enum LogCategory: String, CaseIterable, Codable, Identifiable, Sendable {
    case cleaning
    case uninstall
    case restore
    case homebrew
    case containers
    case processes
    case launchItems
    case extensions
    case associations
    case hosts
    case environment
    case simulators
    case snapshots
    case backups
    case spotlight
    case metadata
    case archives
    case commandLine
    case error

    package var id: Self { self }
}

package struct LogLine: Codable, Hashable, Sendable {
    package enum Kind: String, Codable, Sendable {
        case output
        case removed
        case simulated
        case missing
        case refused
        case failed
        case created
        case problem
    }

    package let kind: Kind
    package let text: String
    package let reason: String?

    package init(_ kind: Kind, _ text: String, reason: String? = nil) {
        self.kind = kind
        self.text = LogRedactor.maskingSecrets(in: text)
        self.reason = reason.map(LogRedactor.maskingSecrets)
    }

    package init(_ outcome: CleaningOutcome) {
        let kind: Kind = switch outcome.result {
        case .trashed: .removed
        case .simulated: .simulated
        case .alreadyRemoved: .missing
        case .refused: .refused
        case .failed: .failed
        }
        self.init(kind, outcome.url.path, reason: outcome.problem)
    }

    package var isProblem: Bool { [.refused, .failed, .problem].contains(kind) }
}

package struct LogRecord: Identifiable, Hashable, Sendable {
    package enum Source: String, Codable, Sendable {
        case application
        case terminal
    }

    package enum Status: String, Codable, Sendable {
        case unfinished
        case succeeded
        case partial
        case failed
        case cancelled
    }

    package struct Entry: Hashable, Sendable {
        package let date: Date
        package let line: LogLine
    }

    package let id: UUID
    package let date: Date
    package let source: Source
    package let category: LogCategory
    package let subject: String
    package let isSimulation: Bool
    package internal(set) var entries: [Entry] = []
    package internal(set) var status = Status.unfinished
    package internal(set) var endDate: Date?

    package var duration: Duration? { endDate.map { .seconds(max(0, $0.timeIntervalSince(date))) } }
    package var hasProblem: Bool { [.partial, .failed].contains(status) }

    package func matches(_ search: String) -> Bool {
        search.isEmpty || String(localized: category.title).localizedStandardContains(search)
            || subject.localizedStandardContains(search)
            || entries.contains { $0.line.label.localizedStandardContains(search) }
    }
}

extension LogCategory {
    package var title: LocalizedStringResource {
        switch self {
        case .cleaning: "Nettoyage"
        case .uninstall: "Désinstallation"
        case .restore: "Restauration"
        case .homebrew: "Homebrew"
        case .containers: "Docker et Podman"
        case .processes: "Arrêt d'un processus"
        case .launchItems: "Éléments de démarrage"
        case .extensions: "Extensions"
        case .associations: "Associations"
        case .hosts: "Fichier hosts"
        case .environment: "Environnement"
        case .simulators: "Simulateurs"
        case .snapshots: "Instantanés Time Machine"
        case .backups: "Exclusions Time Machine"
        case .spotlight: "Spotlight"
        case .metadata: "Métadonnées"
        case .archives: "Archives"
        case .commandLine: "Commande du terminal"
        case .error: "Erreur"
        }
    }
}

extension LogRecord.Source {
    package var label: LocalizedStringResource {
        switch self {
        case .application: "Application"
        case .terminal: "Terminal"
        }
    }
}

extension LogRecord.Status {
    package var label: LocalizedStringResource {
        switch self {
        case .unfinished: "Non terminé"
        case .succeeded: "Terminé"
        case .partial: "Terminé avec des problèmes"
        case .failed: "Échec"
        case .cancelled: "Interrompu"
        }
    }
}

extension LogLine {
    package var label: String {
        let reason = reason ?? ""
        return switch kind {
        case .output, .problem: text
        case .removed: String(localized: "Supprimé : \(text)")
        case .simulated: String(localized: "Serait supprimé : \(text)")
        case .missing: String(localized: "Déjà absent : \(text)")
        case .refused: String(localized: "Conservé : \(text) (\(reason))")
        case .failed: String(localized: "Échec : \(text) (\(reason))")
        case .created: String(localized: "Copie créée : \(text)")
        }
    }
}
