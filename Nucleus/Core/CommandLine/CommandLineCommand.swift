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

    case status, check, apps, scan, orphans, rosetta, projects, models, launch, processes, crashes, ports, battery, disk
    case env, keys, repos, containers, dns, protection, trust, archive, report, brew, log, help
    case clean, uninstall, duplicates
    case stop, hosts, sanitize, extract, compress

    package static let program = "nucleus"

    package var id: Self { self }

    package var options: [CommandLineOption] {
        switch self {
        case .report, .help: []
        case .compress: CommandLineOption.Scope.action.options + CommandLineOption.Scope.archive.options
        default: CommandLineOption.Scope(purpose).options
        }
    }

    package var purpose: Purpose {
        switch self {
        case .clean, .uninstall, .duplicates: .cleaning
        case .stop, .hosts, .sanitize, .extract, .compress: .action
        case .status, .check, .apps, .scan, .orphans, .rosetta, .projects, .models, .launch, .processes, .crashes, .ports, .battery, .disk,
             .env, .keys, .repos, .containers, .dns, .protection, .trust, .archive, .report, .brew, .log, .help: .analysis
        }
    }

    package var signature: String {
        switch self {
        case .scan, .trust, .uninstall: "\(rawValue) <\(String(localized: "nom"))>"
        case .duplicates: "\(rawValue) <\(String(localized: "dossier"))>"
        case .disk: "\(rawValue) [\(String(localized: "dossier"))]"
        case .launch: "\(rawValue) [\(String(localized: "identifiant"))]"
        case .log: "\(rawValue) [\(String(localized: "texte"))]"
        case .containers: "\(rawValue) [\(String(localized: "nom"))]"
        case .dns: "\(rawValue) <\(String(localized: "domaine"))>"
        case .stop: "\(rawValue) <PID>"
        case .hosts: "\(rawValue) [enable|disable <\(String(localized: "nom"))>]"
        case .sanitize: "\(rawValue) <\(String(localized: "fichier"))>..."
        case .archive: "\(rawValue) <\(String(localized: "archive"))>"
        case .extract: "\(rawValue) <\(String(localized: "archive"))>..."
        case .compress: "\(rawValue) <\(String(localized: "archive"))> <\(String(localized: "fichier"))>..."
        case .status, .check, .apps, .orphans, .rosetta, .projects, .models, .processes, .crashes, .ports, .battery, .env, .keys, .repos,
             .protection, .report, .brew, .help, .clean: rawValue
        }
    }

    package var summary: LocalizedStringResource {
        switch self {
        case .status: "Résume l'espace disque, les caches et Homebrew"
        case .check: "Passe votre Mac en revue et liste ce qui mérite votre attention"
        case .rosetta: "Liste les logiciels conçus pour les Mac Intel"
        case .models: "Liste les modèles d'IA enregistrés sur ce Mac"
        case .crashes: "Liste les applications qui ont planté"
        case .repos: "Liste les dépôts Git et ce qui n'est pas encore envoyé"
        case .containers: "Liste les conteneurs Docker et Podman, ou affiche les derniers messages de l'un d'eux"
        case .dns: "Interroge vos serveurs DNS sur un domaine"
        case .protection: "Vérifie les protections de macOS"
        case .trust: "Montre l'éditeur, la signature, l'origine et les accès d'une application"
        case .report: "Prépare un diagnostic anonyme à joindre à une demande d'aide"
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
        case .archive: "Liste le contenu d'une archive et ce qui mérite votre attention"
        case .extract: "Extrait des archives dans le dossier courant, sans rien remplacer"
        case .compress: "Crée une archive au format indiqué par son nom : zip, 7z, tar, tar.gz, tar.bz2 ou tar.xz"
        }
    }
}

package enum CommandLineOption: String, CaseIterable, Identifiable, Sendable {
    package enum Scope: String, CaseIterable, Identifiable, Sendable {
        case analysis
        case action
        case archive

        init(_ purpose: CommandLineCommand.Purpose) {
            self = purpose == .analysis ? .analysis : .action
        }

        package var id: Self { self }

        package var title: LocalizedStringResource {
            switch self {
            case .analysis: "Option des commandes qui analysent"
            case .action: "Options des commandes qui nettoient ou agissent"
            case .archive: "Option de la commande compress"
            }
        }

        package var options: [CommandLineOption] {
            switch self {
            case .analysis: [.json]
            case .action: [.simulation, .confirmation]
            case .archive: [.password]
            }
        }
    }

    case json = "--json"
    case simulation = "--dry-run"
    case confirmation = "--yes"
    case password = "--password"

    package static let note: LocalizedStringResource = "Les exclusions, les points ignorés et le mode simulation de l'application s'appliquent aussi dans le terminal."

    package var id: Self { self }

    package var summary: LocalizedStringResource {
        switch self {
        case .json: "Donne le résultat en JSON, pour un script"
        case .simulation: "Montre ce qui serait fait, sans rien modifier"
        case .confirmation: "Ne demande pas de confirmation"
        case .password: "Demande un mot de passe et chiffre l'archive, en zip ou en 7z"
        }
    }
}
