import Foundation

enum AppSection: String, CaseIterable, Identifiable {
    case overview
    case uninstaller
    case orphans
    case compatibility
    case associations
    case storage
    case diskMap
    case duplicates
    case archives
    case backups
    case launchItems
    case processes
    case crashes
    case network
    case battery
    case extensions
    case spotlight
    case keyboardCleaning
    case packages
    case dependencies
    case services
    case profiles
    case repositories
    case containers
    case environment
    case hosts
    case keys
    case protection
    case privacy
    case integrity
    case metadata
    case activity
    case settings
    case help
    case about

    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .overview: "Bilan"
        case .uninstaller: "Désinstalleur"
        case .orphans: "Fichiers orphelins"
        case .compatibility: "Compatibilité"
        case .associations: "Associations"
        case .storage: "Espace disque"
        case .diskMap: "Carte du disque"
        case .duplicates: "Doublons"
        case .archives: "Archives"
        case .backups: "Sauvegardes"
        case .launchItems: "Éléments de démarrage"
        case .processes: "Processus actifs"
        case .crashes: "Plantages"
        case .network: "Réseau"
        case .battery: "Batterie et veille"
        case .extensions: "Extensions et polices"
        case .spotlight: "Spotlight"
        case .keyboardCleaning: "Nettoyage du clavier"
        case .packages: "Paquets et casks"
        case .dependencies: "Dépendances"
        case .services: "Services et dépôts"
        case .profiles: "Profils"
        case .repositories: "Dépôts Git"
        case .containers: "Conteneurs"
        case .environment: "Environnement"
        case .hosts: "Fichier hosts"
        case .keys: "Clés et certificats"
        case .protection: "Protection du Mac"
        case .privacy: "Confidentialité"
        case .integrity: "Signatures"
        case .metadata: "Métadonnées"
        case .activity: "Historique et quarantaine"
        case .settings: "Réglages"
        case .help: "Aide"
        case .about: "À propos"
        }
    }

    var symbol: String {
        switch self {
        case .overview: "gauge.with.dots.needle.67percent"
        case .uninstaller: "square.grid.2x2"
        case .orphans: "questionmark.folder"
        case .compatibility: "memorychip"
        case .associations: "doc.badge.gearshape"
        case .storage: "internaldrive"
        case .diskMap: "square.grid.3x3.square"
        case .duplicates: "square.on.square"
        case .archives: "doc.zipper"
        case .backups: "clock.arrow.2.circlepath"
        case .launchItems: "power"
        case .processes: "cpu"
        case .crashes: "bolt.trianglebadge.exclamationmark"
        case .network: "network"
        case .battery: "battery.75percent"
        case .extensions: "puzzlepiece.extension"
        case .spotlight: "sparkle.magnifyingglass"
        case .keyboardCleaning: "keyboard"
        case .packages: "shippingbox"
        case .dependencies: "point.3.connected.trianglepath.dotted"
        case .services: "gearshape.2"
        case .profiles: "doc.text"
        case .repositories: "arrow.triangle.branch"
        case .containers: "cube.transparent"
        case .environment: "terminal"
        case .hosts: "list.bullet.rectangle"
        case .keys: "key"
        case .protection: "lock.shield"
        case .privacy: "hand.raised"
        case .integrity: "checkmark.seal"
        case .metadata: "photo.badge.checkmark"
        case .activity: "clock.arrow.circlepath"
        case .settings: "gearshape"
        case .help: "questionmark.circle"
        case .about: "atom"
        }
    }

    var summary: LocalizedStringResource {
        switch self {
        case .overview: "Passe votre Mac en revue et montre ce qui mérite votre attention."
        case .uninstaller: "Supprime une application et les fichiers qu'elle laisse, classés par niveau de certitude."
        case .orphans: "Retrouve ce qu'ont laissé des applications déjà supprimées."
        case .compatibility: "Repère les logiciels conçus pour les Mac Intel, que macOS 28 ne prendra presque plus en charge."
        case .associations: "Choisit l'application qui ouvre chaque type de fichier et répare le menu Ouvrir avec."
        case .storage: "Libère de la place : caches, projets, Docker, Podman, gros fichiers, versions de Node et Python, modèles d'IA et simulateurs."
        case .diskMap: "Dessine ce qui prend de la place dans un dossier ou sur tout le disque."
        case .duplicates: "Retrouve les fichiers identiques et garde toujours un exemplaire."
        case .archives: "Ouvre, vérifie et extrait les archives ZIP, 7z, RAR, tar et bien d'autres, et en crée, avec mot de passe ou en plusieurs parties."
        case .backups: "Supprime les instantanés Time Machine, choisit les dossiers à ne plus sauvegarder et montre les sauvegardes d'iPhone et d'iPad."
        case .launchItems: "Montre ce qui se lance en arrière-plan et permet de le désactiver."
        case .processes: "Montre ce qui sollicite le processeur, la mémoire et le disque, et permet d'arrêter un programme."
        case .crashes: "Montre quelles applications ont planté, quand et pourquoi."
        case .network: "Montre quel programme occupe un port, permet de l'arrêter, liste les connexions de vos applications et teste vos serveurs DNS."
        case .battery: "Affiche l'usure et la charge de la batterie, et ce qui empêche votre Mac de se mettre en veille."
        case .extensions: "Liste les modules ajoutés au Finder, à Safari ou au système, et les polices que vous avez ajoutées."
        case .spotlight: "Reconstruit l'index d'un disque quand la recherche de macOS oublie des fichiers."
        case .keyboardCleaning: "Bloque le clavier, le trackpad et la souris et assombrit l'écran, le temps de nettoyer votre Mac."
        case .packages: "Installe, met à jour et désinstalle les paquets Homebrew."
        case .dependencies: "Montre pourquoi un paquet est installé et ce qui en a besoin."
        case .services: "Démarre et arrête les services Homebrew, ajoute et retire des dépôts tiers."
        case .profiles: "Exporte et importe un Brewfile pour retrouver vos logiciels sur un autre Mac."
        case .repositories: "Retrouve vos dépôts Git et signale les modifications et les commits qui n'existent que sur ce Mac."
        case .containers: "Montre l'état de vos conteneurs Docker et Podman et leurs derniers messages, sans rien y changer."
        case .environment: "Vérifie le PATH de votre terminal, ses dossiers introuvables ou en double, et l'origine de chaque variable."
        case .hosts: "Active ou désactive des noms et des profils du fichier /etc/hosts, avec sauvegarde et annulation."
        case .keys: "Liste vos clés SSH et les certificats expirés de votre Trousseau."
        case .protection: "Vérifie le chiffrement, le coupe-feu, les mises à jour et les autres protections de macOS."
        case .privacy: "Montre quelles applications ont accès au disque, à l'écran ou au clavier."
        case .integrity: "Identifie l'éditeur de chaque application et vérifie que ses fichiers n'ont pas été modifiés."
        case .metadata: "Crée des copies de vos photos et fichiers sans position GPS ni autres informations cachées, avant un partage."
        case .activity: "Restaure ce que Nucleus a mis à la Corbeille, annule ses modifications système, garde le journal complet de ses opérations et montre l'origine des fichiers téléchargés."
        case .settings: "Apparence, langue, rubriques affichées, mode simulation, exclusions, surveillance et commande du terminal."
        case .help: "Présente les fonctionnalités, les commandes du terminal et les raccourcis."
        case .about: "Version, mises à jour et nouveautés de Nucleus."
        }
    }

    var showsStorageBar: Bool {
        [.uninstaller, .compatibility, .associations, .launchItems, .extensions, .privacy, .integrity, .activity].contains(self)
    }

    var canBeHidden: Bool { ![.overview, .settings, .help, .about].contains(self) }
}

enum AppSectionGroup: String, CaseIterable, Identifiable {
    case applications
    case storage
    case system
    case homebrew
    case developer
    case security

    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .applications: "Applications"
        case .storage: "Stockage"
        case .system: "Système et démarrage"
        case .homebrew: "Homebrew"
        case .developer: "Développement"
        case .security: "Sécurité et audit"
        }
    }

    var sections: [AppSection] {
        switch self {
        case .applications: [.uninstaller, .orphans, .compatibility, .associations]
        case .storage: [.storage, .diskMap, .duplicates, .archives, .backups]
        case .system: [.launchItems, .processes, .crashes, .network, .battery, .extensions, .spotlight, .keyboardCleaning]
        case .homebrew: [.packages, .dependencies, .services, .profiles]
        case .developer: [.repositories, .containers, .environment, .hosts, .keys]
        case .security: [.protection, .privacy, .integrity, .metadata, .activity]
        }
    }
}
