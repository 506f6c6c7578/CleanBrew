import Foundation

package enum FinderService: String, CaseIterable, Sendable {
    case compress = "Compress with Nucleus"
    case extract = "Extract with Nucleus"
    case removeMetadata = "Remove Metadata with Nucleus"

    package var title: LocalizedStringResource {
        switch self {
        case .compress: "Compresser..."
        case .extract: "Extraire..."
        case .removeMetadata: "Retirer les métadonnées..."
        }
    }

    package var symbol: String {
        switch self {
        case .compress: "plus.rectangle.on.folder"
        case .extract: "doc.zipper"
        case .removeMetadata: "photo.badge.checkmark"
        }
    }

    package func accepts(_ files: [URL]) -> Bool {
        switch self {
        case .compress: !files.isEmpty
        case .extract: !files.isEmpty && files.allSatisfy { ArchiveFile.hasArchiveName($0.lastPathComponent) }
        case .removeMetadata: !files.isEmpty && files.allSatisfy { !$0.hasDirectoryPath }
        }
    }
}
