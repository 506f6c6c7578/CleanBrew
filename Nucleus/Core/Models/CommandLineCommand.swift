import Foundation

package enum CommandLineCommand: String, CaseIterable, Identifiable, Sendable {
    package enum Purpose: String, CaseIterable, Identifiable, Sendable {
        case analysis
        case cleaning

        package var id: Self { self }
        package var commands: [CommandLineCommand] { CommandLineCommand.allCases.filter { $0.purpose == self } }

        package var title: LocalizedStringResource {
            switch self {
            case .analysis: "Analyser, sans rien modifier"
            case .cleaning: "Nettoyer"
            }
        }
    }

    case status, apps, scan, orphans, projects, launch, ports, brew, help, clean, uninstall

    package static let program = "nucleus"

    package var id: Self { self }
    package var isDestructive: Bool { purpose == .cleaning }

    package var purpose: Purpose {
        switch self {
        case .clean, .uninstall: .cleaning
        case .status, .apps, .scan, .orphans, .projects, .launch, .ports, .brew, .help: .analysis
        }
    }

    package var signature: String {
        switch self {
        case .scan, .uninstall: "\(rawValue) <\(String(localized: "nom"))>"
        case .status, .apps, .orphans, .projects, .launch, .ports, .brew, .help, .clean: rawValue
        }
    }

    package var summary: LocalizedStringResource {
        switch self {
        case .status: "Résume l'espace disque, les caches et Homebrew"
        case .apps: "Liste les applications et leur source"
        case .scan: "Analyse les résidus d'une application"
        case .orphans: "Liste les dossiers orphelins"
        case .projects: "Liste les dépendances de projets recréables"
        case .launch: "Liste les agents et démons"
        case .ports: "Liste les ports en écoute et leur processus"
        case .brew: "Résume l'inventaire Homebrew"
        case .help: "Affiche cette liste dans le terminal"
        case .clean: "Met à la Corbeille les caches des applications fermées et des outils de développement"
        case .uninstall: "Désinstalle une application et ses résidus sûrs"
        }
    }
}

package enum CommandLineOption: String, CaseIterable, Identifiable, Sendable {
    case simulation = "--dry-run"
    case confirmation = "--yes"

    package static let title: LocalizedStringResource = "Options de clean et uninstall"
    package static let note: LocalizedStringResource = "Les exclusions et le mode simulation de l'application s'appliquent aussi dans le terminal."

    package var id: Self { self }

    package var summary: LocalizedStringResource {
        switch self {
        case .simulation: "Montre ce qui serait supprimé, sans rien modifier"
        case .confirmation: "Ne demande pas de confirmation"
        }
    }
}
