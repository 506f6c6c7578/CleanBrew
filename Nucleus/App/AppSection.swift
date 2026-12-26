import Foundation

enum AppSection: String, CaseIterable, Identifiable {
    case uninstaller
    case orphans
    case associations
    case launchItems
    case extensions
    case storage
    case network
    case spotlight
    case packages
    case dependencies
    case services
    case profiles
    case privacy
    case integrity
    case activity
    case settings
    case help
    case about

    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .uninstaller: "Désinstalleur"
        case .orphans: "Fichiers orphelins"
        case .associations: "Associations"
        case .launchItems: "Éléments de démarrage"
        case .extensions: "Extensions et polices"
        case .storage: "Espace disque"
        case .network: "Réseau"
        case .spotlight: "Spotlight"
        case .packages: "Paquets et casks"
        case .dependencies: "Dépendances"
        case .services: "Services et dépôts"
        case .profiles: "Profils"
        case .privacy: "Confidentialité"
        case .integrity: "Signatures"
        case .activity: "Historique et quarantaine"
        case .settings: "Réglages"
        case .help: "Aide"
        case .about: "À propos"
        }
    }

    var symbol: String {
        switch self {
        case .uninstaller: "square.grid.2x2"
        case .orphans: "questionmark.folder"
        case .associations: "doc.badge.gearshape"
        case .launchItems: "power"
        case .extensions: "puzzlepiece.extension"
        case .storage: "internaldrive"
        case .network: "network"
        case .spotlight: "sparkle.magnifyingglass"
        case .packages: "shippingbox"
        case .dependencies: "point.3.connected.trianglepath.dotted"
        case .services: "gearshape.2"
        case .profiles: "doc.text"
        case .privacy: "hand.raised"
        case .integrity: "checkmark.seal"
        case .activity: "clock.arrow.circlepath"
        case .settings: "gearshape"
        case .help: "questionmark.circle"
        case .about: "atom"
        }
    }

    var summary: LocalizedStringResource {
        switch self {
        case .uninstaller: "Supprime une application et les fichiers qu'elle laisse, classés par niveau de certitude."
        case .orphans: "Retrouve ce qu'ont laissé des applications déjà supprimées."
        case .associations: "Choisit l'application qui ouvre chaque type de fichier et répare le menu Ouvrir avec."
        case .launchItems: "Montre ce qui se lance en arrière-plan et permet de le désactiver."
        case .extensions: "Liste les modules ajoutés au Finder, à Safari ou au système, et les polices que vous avez ajoutées."
        case .storage: "Libère de la place : caches, projets, Docker, gros fichiers, simulateurs Xcode et instantanés Time Machine."
        case .network: "Montre quel programme occupe un port, permet de l'arrêter et liste les connexions de vos applications."
        case .spotlight: "Reconstruit l'index d'un disque quand la recherche de macOS oublie des fichiers."
        case .packages: "Installe, met à jour et désinstalle les paquets Homebrew."
        case .dependencies: "Montre pourquoi un paquet est installé et ce qui en a besoin."
        case .services: "Démarre et arrête les services Homebrew, ajoute et retire des dépôts tiers."
        case .profiles: "Exporte et importe un Brewfile pour retrouver vos logiciels sur un autre Mac."
        case .privacy: "Montre quelles applications ont accès au disque, à l'écran ou au clavier."
        case .integrity: "Identifie l'éditeur de chaque application et vérifie que ses fichiers n'ont pas été modifiés."
        case .activity: "Restaure ce que Nucleus a mis à la Corbeille et montre l'origine des fichiers téléchargés."
        case .settings: "Mode simulation, exclusions, surveillance depuis la barre des menus et commande du terminal."
        case .help: "Présente les fonctionnalités, les commandes du terminal et les raccourcis."
        case .about: "Version, mises à jour et nouveautés de Nucleus."
        }
    }

    var showsStorageBar: Bool {
        ![.orphans, .storage, .packages, .dependencies, .services, .profiles, .network, .spotlight, .settings, .help, .about].contains(self)
    }
}

enum AppSectionGroup: String, CaseIterable, Identifiable {
    case applications
    case system
    case homebrew
    case security

    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .applications: "Applications"
        case .system: "Système et démarrage"
        case .homebrew: "Homebrew"
        case .security: "Sécurité et audit"
        }
    }

    var sections: [AppSection] {
        switch self {
        case .applications: [.uninstaller, .orphans, .associations]
        case .system: [.launchItems, .extensions, .storage, .network, .spotlight]
        case .homebrew: [.packages, .dependencies, .services, .profiles]
        case .security: [.privacy, .integrity, .activity]
        }
    }
}
