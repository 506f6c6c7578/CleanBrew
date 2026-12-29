import Foundation
import ImageIO
import UniformTypeIdentifiers

package struct MetadataReport: Identifiable, Hashable, Sendable {
    package enum Finding: String, CaseIterable, Sendable {
        case location
        case date
        case device
        case software
        case author
        case description
        case previousVersions
        case other
    }

    package let url: URL
    package let isContentExamined: Bool
    package let findings: [Finding]
    package let attributes: [String]

    package var id: String { url.path }
    package var isClean: Bool { isContentExamined && findings.isEmpty && attributes.isEmpty }
}

package enum MetadataError: DescribedError, Sendable {
    case unsupported
    case unreadable
    case notCleaned
    case unsupportedDocument
    case encrypted
    case signed

    package var message: LocalizedStringResource {
        switch self {
        case .unsupported: "Ce type de fichier n'est pas pris en charge. Nucleus traite les images JPEG, PNG, HEIC et TIFF, les vidéos, les sons, les PDF et les textes."
        case .unreadable: "Le fichier ne peut pas être lu"
        case .notCleaned: "Des métadonnées resteraient dans la copie : elle n'a pas été créée"
        case .unsupportedDocument: "La structure de ce PDF n'est pas reconnue : aucune copie ne sera créée"
        case .encrypted: "Ce PDF est chiffré : ses métadonnées ne peuvent pas être retirées sans son mot de passe"
        case .signed: "Ce PDF est signé : retirer ses métadonnées annulerait sa signature"
        }
    }
}

package struct MetadataCleaner: Sendable {
    private static let imageTypes: [UTType] = [.jpeg, .png, .heic, .tiff]
    private static let documentTypes: [UTType] = [.audiovisualContent, .plainText]
    private static let refusedTypes: [UTType] = [.sourceCode, .script, .executable]
    private static let technicalTags: Set<String> = [
        "BitsPerSample", "ColorSpace", "ComponentsConfiguration", "Compression", "ExifVersion", "FlashPixVersion", "NativeDigest",
        "Orientation", "PhotometricInterpretation", "PixelXDimension", "PixelYDimension", "PlanarConfiguration", "Predictor",
        "ResolutionUnit", "SamplesPerPixel", "SceneCaptureType", "TileLength", "TileWidth", "XResolution", "YCbCrPositioning", "YResolution",
    ]
    private static let deviceTags: Set<String> = ["Make", "Model", "Software", "HostComputer", "LensMake", "LensModel", "BodySerialNumber", "LensSerialNumber"]
    private static let softwareTags: Set<String> = ["CreatorTool", "Producer"]
    private static let authorTags: Set<String> = [
        "Artist", "Byline", "Copyright", "CopyrightNotice", "creator", "rights", "Author", "Company", "Manager", "publisher", "contributor",
    ]
    private static let descriptionTags: Set<String> = [
        "title", "Title", "description", "subject", "Subject", "Keywords", "keywords", "ImageDescription", "Caption/Abstract", "Headline", "ObjectName",
    ]
    private static let systemAttribute = "com.apple.provenance"
    private static let readerPrefix = "iio"
    private static let quality = 0.95

    package init() {}

    package func inspect(_ url: URL) throws -> MetadataReport {
        let type = try type(of: url)
        let isImage = Self.imageTypes.contains(type)
        let findings = if isImage {
            try Self.findings(in: url)
        } else if type == .pdf {
            try Self.withWorkspace { try PDFSanitizer(contentsOf: Self.privateCopy(of: url, in: $0)).findings() }
        } else {
            [MetadataReport.Finding]()
        }
        return MetadataReport(url: url, isContentExamined: isImage || type == .pdf, findings: findings, attributes: Self.attributes(of: url))
    }

    package func plannedCopy(of url: URL) -> URL {
        let name = String(localized: "\(url.deletingPathExtension().lastPathComponent) sans métadonnées")
        let folder = url.deletingLastPathComponent()
        let candidates = [name] + (2 ... 999).map { "\(name) \($0)" }
        let file = candidates.first { !FileInspector.exists(folder.appending(path: $0).path + "." + url.pathExtension) } ?? UUID().uuidString
        return folder.appending(path: file + "." + url.pathExtension)
    }

    package func makeCleanCopy(of url: URL) throws -> URL {
        let type = try type(of: url)
        return try Self.withWorkspace { workspace in
            let copy = workspace.appending(path: "copy." + url.pathExtension)
            if Self.imageTypes.contains(type) {
                try Self.writeImage(from: url, to: copy, type: type)
                guard try Self.findings(in: copy).isEmpty else { throw MetadataError.notCleaned }
            } else if type == .pdf {
                try PDFSanitizer(contentsOf: Self.privateCopy(of: url, in: workspace)).write(to: copy)
            } else {
                guard copyfile(url.path, copy.path, nil, copyfile_flags_t(COPYFILE_DATA | COPYFILE_EXCL)) == 0 else { throw MetadataError.unreadable }
            }
            let destination = plannedCopy(of: url)
            try FileManager.default.moveItem(at: copy, to: destination)
            return destination
        }
    }

    private static func withWorkspace<Result>(_ operation: (URL) throws -> Result) throws -> Result {
        let workspace = FileManager.default.temporaryDirectory.appending(path: "Nucleus-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: workspace, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: workspace) }
        return try operation(workspace)
    }

    private static func privateCopy(of url: URL, in workspace: URL) throws -> URL {
        let copy = workspace.appending(path: "original." + url.pathExtension)
        guard copyfile(url.path, copy.path, nil, copyfile_flags_t(COPYFILE_CLONE)) == 0 else { throw MetadataError.unreadable }
        return copy
    }

    private func type(of url: URL) throws -> UTType {
        guard FileInspector.kind(of: url.path) == .regularFile else { throw MetadataError.unsupported }
        guard FileManager.default.isReadableFile(atPath: url.path) else { throw MetadataError.unreadable }
        guard let type = UTType(filenameExtension: url.pathExtension), !FileManager.default.isExecutableFile(atPath: url.path),
              !Self.refusedTypes.contains(where: type.conforms),
              type == .pdf || Self.imageTypes.contains(type) || Self.documentTypes.contains(where: type.conforms)
        else { throw MetadataError.unsupported }
        return type
    }

    private static func writeImage(from url: URL, to copy: URL, type: UTType) throws {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil), let format = CGImageSourceGetType(source),
              format as String == type.identifier,
              let destination = CGImageDestinationCreateWithURL(copy as CFURL, format, CGImageSourceGetCount(source), nil)
        else { throw MetadataError.unreadable }
        let isWritten = type == .jpeg
            ? copyWithoutMetadata(source, to: destination)
            : encode(source, to: destination)
        guard isWritten else { throw MetadataError.notCleaned }
        if type == .jpeg {
            guard let image = JPEGFile(contents: try Data(contentsOf: copy)).mainImage() else { throw MetadataError.notCleaned }
            try image.write(to: copy)
        }
    }

    private static func copyWithoutMetadata(_ source: CGImageSource, to destination: CGImageDestination) -> Bool {
        let metadata = CGImageMetadataCreateMutable()
        CGImageMetadataSetValueMatchingImageProperty(
            metadata, kCGImagePropertyTIFFDictionary, kCGImagePropertyTIFFOrientation, orientation(of: source, at: 0) as CFNumber
        )
        let options: [CFString: Any] = [kCGImageDestinationMetadata: metadata, kCGImageDestinationMergeMetadata: false]
        return CGImageDestinationCopyImageSource(destination, source, options as CFDictionary, nil)
    }

    private static func encode(_ source: CGImageSource, to destination: CGImageDestination) -> Bool {
        for index in 0 ..< CGImageSourceGetCount(source) {
            guard let image = CGImageSourceCreateImageAtIndex(source, index, nil) else { return false }
            let options: [CFString: Any] = [
                kCGImagePropertyOrientation: orientation(of: source, at: index), kCGImageDestinationLossyCompressionQuality: quality,
            ]
            CGImageDestinationAddImage(destination, image, options as CFDictionary)
        }
        return CGImageDestinationFinalize(destination)
    }

    private static func orientation(of source: CGImageSource, at index: Int) -> Int {
        let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any]
        return properties?[kCGImagePropertyOrientation] as? Int ?? 1
    }

    private static func findings(in url: URL) throws -> [MetadataReport.Finding] {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil), CGImageSourceGetCount(source) > 0 else { throw MetadataError.unreadable }
        return findings(in: source)
    }

    static func findings(in source: CGImageSource) -> [MetadataReport.Finding] {
        let found = (0 ..< CGImageSourceGetCount(source)).flatMap { index in
            names(in: source, at: index).compactMap { finding(for: $0.name, in: $0.group) }
        }
        return MetadataReport.Finding.allCases.filter(Set(found).contains)
    }

    private static func names(in source: CGImageSource, at index: Int) -> [(group: String, name: String)] {
        let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any] ?? [:]
        let groups = [
            kCGImagePropertyGPSDictionary, kCGImagePropertyExifDictionary, kCGImagePropertyExifAuxDictionary,
            kCGImagePropertyTIFFDictionary, kCGImagePropertyIPTCDictionary, kCGImagePropertyMakerAppleDictionary,
        ]
        let declared = groups.flatMap { group in
            ((properties[group] as? [CFString: Any])?.keys.map { $0 as String } ?? []).map { (group: group as String, name: $0) }
        }
        let texts = (properties[kCGImagePropertyPNGDictionary] as? [CFString: Any] ?? [:])
            .filter { $0.value is String }
            .map { (group: kCGImagePropertyPNGDictionary as String, name: $0.key as String) }
        return declared + texts + (CGImageSourceCopyMetadataAtIndex(source, index, nil).map(names) ?? [])
    }

    static func names(in metadata: CGImageMetadata) -> [(group: String, name: String)] {
        (CGImageMetadataCopyTags(metadata) as? [CGImageMetadataTag] ?? []).compactMap { tag in
            guard let name = CGImageMetadataTagCopyName(tag) as String? else { return nil }
            let prefix = CGImageMetadataTagCopyPrefix(tag) as String? ?? ""
            return prefix == Self.readerPrefix ? nil : (group: prefix, name: name)
        }
    }

    static func finding(for name: String, in group: String) -> MetadataReport.Finding? {
        if technicalTags.contains(name) { return nil }
        if group == kCGImagePropertyGPSDictionary as String || name.hasPrefix("GPS") { return .location }
        if name.contains("Date") || name.contains("OffsetTime") || name.contains("SubsecTime") || name.contains("SubSecTime") { return .date }
        if deviceTags.contains(name) || group == kCGImagePropertyMakerAppleDictionary as String { return .device }
        if softwareTags.contains(name) { return .software }
        if authorTags.contains(name) { return .author }
        return descriptionTags.contains(name) ? .description : .other
    }

    private static func attributes(of url: URL) -> [String] {
        let length = listxattr(url.path, nil, 0, XATTR_NOFOLLOW)
        guard length > 0 else { return [] }
        var names = [UInt8](repeating: 0, count: length)
        let count = names.withUnsafeMutableBytes { bytes in
            listxattr(url.path, bytes.baseAddress?.assumingMemoryBound(to: CChar.self), length, XATTR_NOFOLLOW)
        }
        return names.prefix(max(0, count)).split(separator: 0).map { String(decoding: $0, as: UTF8.self) }.filter { $0 != systemAttribute }.sorted()
    }
}
