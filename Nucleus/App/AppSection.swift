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
    case about

    var id: Self { self }

    var title: String {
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
        case .about: "atom"
        }
    }

    var showsStorageBar: Bool {
        ![.orphans, .storage, .packages, .dependencies, .services, .profiles, .network, .spotlight, .settings, .about].contains(self)
    }
}

enum AppSectionGroup: String, CaseIterable, Identifiable {
    case applications = "Applications"
    case system = "Système et démarrage"
    case homebrew = "Homebrew"
    case security = "Sécurité et audit"

    var id: Self { self }

    var sections: [AppSection] {
        switch self {
        case .applications: [.uninstaller, .orphans, .associations]
        case .system: [.launchItems, .extensions, .storage, .network, .spotlight]
        case .homebrew: [.packages, .dependencies, .services, .profiles]
        case .security: [.privacy, .integrity, .activity]
        }
    }
}
