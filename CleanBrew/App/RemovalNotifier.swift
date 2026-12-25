import Foundation
import UserNotifications

@MainActor
final class RemovalNotifier: NSObject, UNUserNotificationCenterDelegate {
    static let settings = Bundle.main.bundleIdentifier.flatMap {
        URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension?id=\($0)")
    }

    private let isAvailable = Bundle.main.bundleIdentifier != nil
    private var onOpen: (@MainActor () -> Void)?

    func activate(onOpen: @escaping @MainActor () -> Void) {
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
        deliver(title: "\(name) a été supprimée", body: "CleanBrew peut rechercher ses fichiers résiduels.")
    }

    func notifyUpdate(version: String) {
        deliver(title: "CleanBrew \(version) est disponible", body: "Ouvrez CleanBrew pour voir les nouveautés et l'installer.")
    }

    func notifyTest() {
        deliver(title: "Les notifications fonctionnent", body: "CleanBrew vous préviendra quand une application sera supprimée.")
    }

    private func deliver(title: String, body: String) {
        guard isAvailable else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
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
        await MainActor.run { onOpen?() }
    }
}
