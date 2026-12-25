import Foundation

package struct PermissionManager: Sendable {
    package static let fullDiskAccessSettings = URL(
        string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_AllFiles"
    )

    private let protectedPaths: [String]

    package init(layout: FileSystemLayout = .system) {
        protectedPaths = [
            layout.sharedLibrary.appending(path: "Application Support/com.apple.TCC/TCC.db").path,
            layout.trash.path,
        ]
    }

    package func hasFullDiskAccess() -> Bool {
        protectedPaths.contains { path in
            let descriptor = open(path, O_RDONLY)
            guard descriptor >= 0 else { return false }
            close(descriptor)
            return true
        }
    }
}
