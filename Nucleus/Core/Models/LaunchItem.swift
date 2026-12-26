import Foundation

package struct LaunchItem: Identifiable, Hashable, Sendable {
    package enum Domain: String, Sendable {
        case userAgent
        case sharedAgent
        case daemon

        package var label: String {
            switch self {
            case .userAgent: "Agent utilisateur"
            case .sharedAgent: "Agent global"
            case .daemon: "Démon système"
            }
        }
    }

    package let file: CleanableFile
    package let label: String
    package let domain: Domain
    package let program: String?
    package let isProgramMissing: Bool
    package let ownerName: String?
    package let isEnabled: Bool
    package let isLoaded: Bool

    package var id: String { file.url.path }
}
