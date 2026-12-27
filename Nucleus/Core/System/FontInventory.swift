import CoreText
import Foundation

package struct FontInventory: Sendable {
    private struct Face: Sendable {
        let file: CleanableFile
        let size: Int64
        let familyName: String
        let styleNames: [String]
        let postScriptNames: [String]
        let version: String?
    }

    private let safety: SafetyGuard

    package init(safety: SafetyGuard) {
        self.safety = safety
    }

    package func scan(progress: WorkProgress? = nil) async -> [FontItem] {
        let faces = await safety.layout.fontDirectories.flatMap(Self.fontFiles).concurrentCompactMap(progress: progress, face)
        let owners = Dictionary(grouping: faces.flatMap { face in face.postScriptNames.map { ($0, face.file.url) } }, by: \.0)
            .mapValues { Set($0.map(\.1)) }
        return faces.map { face in
            let sharing = face.postScriptNames.reduce(into: Set<URL>()) { $0.formUnion(owners[$1] ?? []) }
            return FontItem(
                file: face.file,
                familyName: face.familyName,
                styleNames: face.styleNames,
                postScriptNames: face.postScriptNames,
                version: face.version,
                size: face.size,
                duplicates: sharing.subtracting([face.file.url]).sorted { $0.path < $1.path }
            )
        }
        .sorted { ($0.familyName.lowercased(), $0.id) < ($1.familyName.lowercased(), $1.id) }
    }

    private static func fontFiles(in directory: URL) -> [URL] {
        guard let enumerator = FileManager.default.enumerator(
            at: directory,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) else { return [] }
        return enumerator.compactMap { $0 as? URL }.filter { SafetyGuard.fontExtensions.contains($0.pathExtension.lowercased()) }
    }

    @Sendable
    private func face(at url: URL) -> Face? {
        guard let file = try? safety.cleanableFile(at: url, scope: .font),
              let size = FileInspector.size(of: url),
              let descriptors = CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [CTFontDescriptor]
        else { return nil }
        func names(_ attribute: CFString) -> [String] {
            descriptors.compactMap { CTFontDescriptorCopyAttribute($0, attribute) as? String }
        }
        let postScriptNames = names(kCTFontNameAttribute)
        guard let first = descriptors.first, !postScriptNames.isEmpty else { return nil }
        return Face(
            file: file,
            size: size,
            familyName: names(kCTFontFamilyNameAttribute).first ?? url.deletingPathExtension().lastPathComponent,
            styleNames: names(kCTFontStyleNameAttribute),
            postScriptNames: postScriptNames,
            version: Self.version(of: first)
        )
    }

    private static func version(of descriptor: CTFontDescriptor) -> String? {
        let name = CTFontCopyName(CTFontCreateWithFontDescriptor(descriptor, 0, nil), kCTFontVersionNameKey) as String?
        return name?.firstMatch(of: #/\d+(\.\d+)*/#).map { String($0.0) }
    }
}
