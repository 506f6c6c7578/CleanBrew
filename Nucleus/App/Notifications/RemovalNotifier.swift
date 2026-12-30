import Foundation
import NucleusCore
import UserNotifications

@MainActor
final class RemovalNotifier: NSObject, UNUserNotificationCenterDelegate {
    enum Subject {
        case removal
        case launchItem(LaunchItem.ID)
        case projects
        case review
        case packages
        case general

        private static let removalKey = "removal"
        private static let launchItemKey = "launchItem"
        private static let projectsKey = "projects"
        private static let reviewKey = "review"
        private static let packagesKey = "packages"

        init(userInfo: [AnyHashable: Any]) {
            if let id = userInfo[Self.launchItemKey] as? String {
                self = .launchItem(id)
            } else if userInfo[Self.projectsKey] != nil {
                self = .projects
            } else if userInfo[Self.reviewKey] != nil {
                self = .review
            } else if userInfo[Self.packagesKey] != nil {
                self = .packages
            } else {
                self = userInfo[Self.removalKey] == nil ? .general : .removal
            }
        }

        var userInfo: [String: String] {
            switch self {
            case .removal: [Self.removalKey: ""]
            case let .launchItem(id): [Self.launchItemKey: id]
            case .projects: [Self.projectsKey: ""]
            case .review: [Self.reviewKey: ""]
            case .packages: [Self.packagesKey: ""]
            case .general: [:]
            }
        }
    }

    static let settings = Bundle.main.bundleIdentifier.flatMap {
        URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension?id=\($0)")
    }

    private let isAvailable = Bundle.main.bundleURL.pathExtension == "app"
    private var onOpen: (@MainActor (Subject) -> Void)?

    func activate(onOpen: @escaping @MainActor (Subject) -> Void) {
        guard isAvailable else { return }
        self.onOpen = onOpen
        UNUserNotificationCenter.current().delegate = self
    }

    @discardableResult
    func requestAuthorization() async -> Bool {
        guard isAvailable else { return false }
        return (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert])) ?? false
    }

    func notifyRemoval(of name: String) {
        deliver(title: String(localized: "\(name) a été supprimée"), body: String(localized: "Nucleus peut rechercher ses fichiers résiduels."), subject: .removal)
    }

    func notifyLaunchItem(_ item: LaunchItem) {
        deliver(
            title: String(localized: "\(item.ownerName ?? item.label) se lancera en arrière-plan"),
            body: item.publisher ?? String(localized: "Nucleus n'a pas pu identifier son éditeur."),
            subject: .launchItem(item.id)
        )
    }

    func notifyInactiveProjects(size: Int64) {
        deliver(
            title: String(localized: "\(size.formatted(.byteCount(style: .file))) dans des projets inactifs"),
            body: String(localized: "Leurs dépendances n'ont pas servi depuis trois mois et peuvent être recréées."),
            subject: .projects
        )
    }

    func notifyFindings(_ findings: [ReviewFinding]) {
        deliver(
            title: String(localized: "\(findings.count) nouveaux points à examiner"),
            body: findings.map(\.title).formatted(.list(type: .and)),
            subject: .review
        )
    }

    func notifyPackageUpdates(_ names: [String]) {
        deliver(
            title: String(localized: "\(names.count) paquets Homebrew à mettre à jour"),
            body: names.formatted(.list(type: .and)),
            subject: .packages
        )
    }

    func notifyUpdate(version: String) {
        deliver(title: String(localized: "Nucleus \(version) est disponible"), body: String(localized: "Ouvrez Nucleus pour voir les nouveautés et l'installer."))
    }

    func notifyTest() {
        deliver(title: String(localized: "Les notifications fonctionnent"), body: String(localized: "Nucleus vous préviendra quand une application sera supprimée."))
    }

    private func deliver(title: String, body: String, subject: Subject = .general) {
        guard isAvailable else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.userInfo = subject.userInfo
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        Task { try? await UNUserNotificationCenter.current().add(request) }
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .list]
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        let subject = Subject(userInfo: response.notification.request.content.userInfo)
        await MainActor.run { onOpen?(subject) }
    }
}
