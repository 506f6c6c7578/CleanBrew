import Foundation
import NucleusCore

@MainActor
final class ProjectReminder {
    private static let period: TimeInterval = 7 * 86400
    private nonisolated static let inactivity: TimeInterval = 90 * 86400
    private static let checkInterval: TimeInterval = 86400

    private var scheduler: NSBackgroundActivityScheduler?

    func start(_ action: @escaping @MainActor () async -> Void) {
        guard scheduler == nil else { return }
        let scheduler = NSBackgroundActivityScheduler(identifier: "\(StoredPreferences.applicationIdentifier).projects")
        scheduler.repeats = true
        scheduler.interval = Self.checkInterval
        scheduler.qualityOfService = .background
        scheduler.schedule { completion in
            Task {
                await action()
                completion(.finished)
            }
        }
        self.scheduler = scheduler
    }

    func stop() {
        scheduler?.invalidate()
        scheduler = nil
    }

    static func isDue(since lastReminder: Date?) -> Bool {
        lastReminder.map { Date.now.timeIntervalSince($0) >= period } ?? true
    }

    nonisolated static func inactiveProjects(safety: SafetyGuard) async -> [ProjectArtifactItem] {
        await Task.detached(priority: .background) {
            let limit = Date.now.addingTimeInterval(-inactivity)
            return await ProjectArtifactInventory(safety: safety).scan().filter { $0.isInactive(since: limit) }
        }.value
    }
}
