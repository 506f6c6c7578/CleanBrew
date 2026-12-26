import Foundation
import UniformTypeIdentifiers

package struct LargeFile: Identifiable, Hashable, Sendable {
    package enum Kind: String, CaseIterable, Sendable {
        case installer
        case archive
        case video
        case other

        package var title: LocalizedStringResource {
            switch self {
            case .installer: "Images disque et installateurs"
            case .archive: "Archives"
            case .video: "Vidéos"
            case .other: "Autres"
            }
        }

        private static let installerExtensions: Set<String> = ["dmg", "iso", "pkg", "mpkg", "xip", "ipsw"]

        init(fileExtension: String) {
            let type = UTType(filenameExtension: fileExtension)
            if Self.installerExtensions.contains(fileExtension.lowercased()) || type?.conforms(to: .diskImage) == true {
                self = .installer
            } else if type?.conforms(to: .archive) == true {
                self = .archive
            } else {
                self = type?.conforms(to: .audiovisualContent) == true ? .video : .other
            }
        }
    }

    package let file: CleanableFile
    package let kind: Kind
    package let size: Int64
    package let dateAdded: Date?

    package var id: String { file.url.path }
}
