import ApplicationServices
import Foundation

package struct PermissionManager: Sendable {
    private let protectedPaths: [String]

    package init(layout: FileSystemLayout = .system) {
        protectedPaths = [
            layout.sharedLibrary.appending(path: "Application Support/com.apple.TCC/TCC.db").path,
            layout.trash.path,
        ]
    }

    package static var hasAccessibility: Bool { AXIsProcessTrusted() }

    package static func requestAccessibility() {
        AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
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
