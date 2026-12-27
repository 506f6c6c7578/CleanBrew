import Foundation

package struct DeviceBackup: Identifiable, Hashable, Sendable {
    package let url: URL
    package let deviceName: String?
    package let productName: String?
    package let systemVersion: String?
    package let date: Date?
    package let isEncrypted: Bool
    package let size: Int64

    package var id: String { url.path }
}

package enum DeviceBackupError: DescribedError, Sendable {
    case inaccessible

    package var message: LocalizedStringResource { "L'accès complet au disque est nécessaire pour lire les sauvegardes d'iPhone et d'iPad" }
}

package struct DeviceBackupInventory: Sendable {
    private let folder: URL

    package init(layout: FileSystemLayout = .system) {
        folder = layout.userLibrary.appending(path: "Application Support/MobileSync/Backup")
    }

    package func backups(progress: WorkProgress? = nil) async throws(DeviceBackupError) -> [DeviceBackup] {
        try await folders().concurrentCompactMap(progress: progress) { url in
            guard FileInspector.kind(of: url.path) == .directory, let size = FileInspector.size(of: url) else { return nil }
            let info = BundleReader.propertyList(at: url.appending(path: "Info.plist"))
            let manifest = BundleReader.propertyList(at: url.appending(path: "Manifest.plist"))
            return DeviceBackup(
                url: url,
                deviceName: info?["Device Name"] as? String,
                productName: info?["Product Name"] as? String,
                systemVersion: info?["Product Version"] as? String,
                date: info?["Last Backup Date"] as? Date,
                isEncrypted: manifest?["IsEncrypted"] as? Bool ?? false,
                size: size
            )
        }
        .sorted { $0.size > $1.size }
    }

    private func folders() throws(DeviceBackupError) -> [URL] {
        do {
            return try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { !$0.hasPrefix(".") }.map { folder.appending(path: $0) }
        } catch CocoaError.fileReadNoSuchFile, CocoaError.fileNoSuchFile {
            return []
        } catch {
            throw .inaccessible
        }
    }
}
