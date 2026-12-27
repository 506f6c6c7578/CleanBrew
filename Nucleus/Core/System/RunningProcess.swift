import Foundation

package struct RunningProcess: Hashable, Sendable {
    package enum Protection: Sendable {
        case nucleus
        case macOS
        case otherUser
        case unidentified

        package var explanation: LocalizedStringResource {
            switch self {
            case .nucleus: "Ce processus est Nucleus"
            case .macOS: "Ce processus appartient à macOS"
            case .otherUser: "Ce processus appartient à un autre utilisateur"
            case .unidentified: "Le programme de ce processus est introuvable"
            }
        }
    }

    private static let systemDirectories = ["/System", "/usr/libexec", "/usr/sbin", "/sbin"]

    package let pid: pid_t
    package let userID: uid_t
    package let startDate: Date
    package let commandName: String
    package let executable: URL?

    package var name: String {
        guard let fileName = executable?.lastPathComponent else { return commandName }
        return commandName.isEmpty || fileName.hasPrefix(commandName) ? fileName : commandName
    }

    package var application: URL? {
        guard let executable,
              let index = executable.pathComponents.firstIndex(where: { $0.lowercased().hasSuffix(".app") })
        else { return nil }
        return URL(filePath: NSString.path(withComponents: Array(executable.pathComponents[...index])))
    }

    package var ownerName: String {
        application?.deletingPathExtension().lastPathComponent ?? name
    }

    package func isSameInstance(as other: RunningProcess) -> Bool {
        pid == other.pid && startDate == other.startDate
    }

    package var protection: Protection? {
        if pid == getpid() { return .nucleus }
        if pid <= 1 || userID == 0 { return .macOS }
        guard let executable else { return .unidentified }
        if Self.systemDirectories.contains(where: { FileInspector.isPath(executable.path, inside: $0) }) { return .macOS }
        return userID == getuid() ? nil : .otherUser
    }
}
