import Foundation

package struct LaunchItem: Identifiable, Hashable, Sendable {
    package enum Domain: String, Sendable {
        case userAgent
        case sharedAgent
        case daemon

        package var label: LocalizedStringResource {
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
    package var arguments: [String] = []
    package var signature: AppSignature?

    package var id: String { file.url.path }
    package var application: URL? {
        guard !isProgramMissing, let program else { return nil }
        return FileInspector.enclosingApplication(of: URL(filePath: program))
    }
    package var delegatesToAppleTool: Bool { signature?.trust == .apple }
    package var hasUntrustedProgram: Bool { signature.map { $0.trust < .developerID } ?? false }
}
