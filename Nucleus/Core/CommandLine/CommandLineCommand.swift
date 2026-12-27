import Foundation

package enum CommandLineCommand: String, CaseIterable, Identifiable, Sendable {
    package enum Purpose: String, CaseIterable, Identifiable, Sendable {
        case analysis
        case cleaning
        case action

        package var id: Self { self }
        package var commands: [CommandLineCommand] { CommandLineCommand.allCases.filter { $0.purpose == self } }

        package var title: LocalizedStringResource {
            switch self {
            case .analysis: "Analyser, sans rien modifier"
            case .cleaning: "Nettoyer"
            case .action: "Agir sur votre Mac"
            }
        }
    }

    case status, apps, scan, orphans, projects, launch, processes, ports, battery, disk, env, keys, brew, log, help
    case clean, uninstall, duplicates
    case stop, hosts, sanitize

    package static let program = "nucleus"

    package var id: Self { self }
    package var acceptsOptions: Bool { purpose != .analysis }

    package var purpose: Purpose {
        switch self {
        case .clean, .uninstall, .duplicates: .cleaning
        case .stop, .hosts, .sanitize: .action
        case .status, .apps, .scan, .orphans, .projects, .launch, .processes, .ports, .battery, .disk, .env, .keys, .brew, .log, .help: .analysis
        }
    }

    package var signature: String {
        switch self {
        case .scan, .uninstall: "\(rawValue) <\(String(localized: "nom"))>"
        case .duplicates: "\(rawValue) <\(String(localized: "dossier"))>"
        case .disk: "\(rawValue) [\(String(localized: "dossier"))]"
        case .launch: "\(rawValue) [\(String(localized: "identifiant"))]"
        case .log: "\(rawValue) [\(String(localized: "texte"))]"
        case .stop: "\(rawValue) <PID>"
        case .hosts: "\(rawValue) [enable|disable <\(String(localized: "nom"))>]"
        case .sanitize: "\(rawValue) <\(String(localized: "fichier"))>..."
        case .status, .apps, .orphans, .projects, .processes, .ports, .battery, .env, .keys, .brew, .help, .clean: rawValue
        }
    }

    package var summary: LocalizedStringResource {
        switch self {
        case .status: "Résume l'espace disque, les caches et Homebrew"
        case .apps: "Liste les applications et leur source"
        case .scan: "Analyse les résidus d'une application"
        case .orphans: "Liste les dossiers orphelins"
        case .projects: "Liste les dépendances de projets recréables"
        case .launch: "Liste les agents et démons, ou détaille l'un d'eux"
        case .processes: "Liste les processus qui sollicitent le plus votre Mac"
        case .battery: "Affiche l'état de la batterie et ce qui empêche la mise en veille"
        case .disk: "Mesure ce qui occupe un dossier, le dossier courant par défaut"
        case .env: "Vérifie le PATH et liste les variables d'environnement"
        case .keys: "Liste les clés SSH et les certificats qui expirent"
        case .ports: "Liste les ports en écoute et leur processus"
        case .brew: "Résume l'inventaire Homebrew"
        case .log: "Affiche le journal complet, ou les opérations qui contiennent un texte"
        case .help: "Affiche cette liste dans le terminal"
        case .clean: "Met à la Corbeille les caches des applications fermées et des outils de développement"
        case .uninstall: "Désinstalle une application et ses résidus sûrs"
        case .duplicates: "Met à la Corbeille les copies identiques d'un dossier, en gardant la plus ancienne"
        case .stop: "Arrête un processus"
        case .hosts: "Affiche le fichier hosts, active ou désactive un nom ou un profil"
        case .sanitize: "Crée des copies sans métadonnées personnelles"
        }
    }
}

package enum CommandLineOption: String, CaseIterable, Identifiable, Sendable {
    case simulation = "--dry-run"
    case confirmation = "--yes"

    package static let title: LocalizedStringResource = "Options des commandes qui nettoient ou agissent"
    package static let note: LocalizedStringResource = "Les exclusions et le mode simulation de l'application s'appliquent aussi dans le terminal."

    package var id: Self { self }

    package var summary: LocalizedStringResource {
        switch self {
        case .simulation: "Montre ce qui serait fait, sans rien modifier"
        case .confirmation: "Ne demande pas de confirmation"
        }
    }
}
