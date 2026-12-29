import Foundation

enum AppPage: Hashable {
    case section(AppSection)
    case storage(StorageTab)
    case backups(BackupsTab)
    case network(NetworkTab)
    case extensions(ExtensionsTab)
    case packages(PackageTab)
    case services(ServicesTab)
    case environment(EnvironmentTab)
    case keys(KeysTab)
    case activity(ActivityTab)
    case settings(SettingsTab)
    case help(HelpTab)

    var section: AppSection {
        switch self {
        case let .section(section): section
        case .storage: .storage
        case .backups: .backups
        case .network: .network
        case .extensions: .extensions
        case .packages: .packages
        case .services: .services
        case .environment: .environment
        case .keys: .keys
        case .activity: .activity
        case .settings: .settings
        case .help: .help
        }
    }
}

extension AppPage {
    var title: LocalizedStringResource {
        switch self {
        case .storage(.summary): section.title
        case .storage(.applications): "Caches"
        case .storage(.development): "Caches de développement"
        case let .storage(tab): tab.title
        case let .backups(tab): tab.title
        case let .extensions(tab): tab.title
        default: section.title
        }
    }

    var showsConsole: Bool {
        self == .storage(.development) || AppSectionGroup.homebrew.sections.contains(section)
    }
}

struct NavigationHistory {
    private static let maximumPages = 50

    private var current: AppPage?
    private var previous: [AppPage] = []
    private var next: [AppPage] = []

    mutating func visit(_ page: AppPage) {
        guard page != current else { return }
        if let current { previous = (previous + [current]).suffix(Self.maximumPages) }
        current = page
        next = []
    }

    func canGoBack(_ isReachable: (AppPage) -> Bool) -> Bool { previous.contains(where: isReachable) }

    func canGoForward(_ isReachable: (AppPage) -> Bool) -> Bool { next.contains(where: isReachable) }

    mutating func goBack(_ isReachable: (AppPage) -> Bool) -> AppPage? {
        move(from: \.previous, to: \.next, isReachable)
    }

    mutating func goForward(_ isReachable: (AppPage) -> Bool) -> AppPage? {
        move(from: \.next, to: \.previous, isReachable)
    }

    private mutating func move(
        from source: WritableKeyPath<Self, [AppPage]>, to destination: WritableKeyPath<Self, [AppPage]>, _ isReachable: (AppPage) -> Bool
    ) -> AppPage? {
        guard let index = self[keyPath: source].lastIndex(where: isReachable) else { return nil }
        let page = self[keyPath: source][index]
        self[keyPath: source].removeSubrange(index...)
        if let current { self[keyPath: destination].append(current) }
        current = page
        return page
    }
}
