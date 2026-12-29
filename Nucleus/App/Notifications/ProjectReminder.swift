import Foundation
import NucleusCore

enum ProjectReminder {
    static let period: TimeInterval = 7 * 86400
    static let checkInterval: TimeInterval = 86400
    private static let inactivity: TimeInterval = 90 * 86400

    static func inactiveProjects(safety: SafetyGuard) async -> [ProjectArtifactItem] {
        await Task.detached(priority: .background) {
            let limit = Date.now.addingTimeInterval(-inactivity)
            return await ProjectArtifactInventory(safety: safety).scan().filter { $0.isInactive(since: limit) }
        }.value
    }
}
