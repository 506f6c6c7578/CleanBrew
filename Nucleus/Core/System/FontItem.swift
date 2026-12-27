import Foundation

package struct FontItem: Identifiable, Hashable, Sendable {
    package let file: CleanableFile
    package let familyName: String
    package let styleNames: [String]
    package let postScriptNames: [String]
    package let version: String?
    package let size: Int64
    package let duplicates: [URL]

    package var id: String { file.url.path }
}
