import CoreGraphics
import Foundation
import ImageIO
@testable import NucleusCore
import Testing
import TestSupport
import UniformTypeIdentifiers

@Suite struct FileToolsTests {
    private let sandbox: Sandbox

    init() throws { sandbox = try Sandbox() }

    @Test func findsIdenticalFiles() async throws {
        let home = sandbox.layout.home
        let content = Data((0 ..< 20000).map { UInt8(truncatingIfNeeded: $0 &* 7) })
        var middle = content
        middle[10000] ^= 1
        let original = try sandbox.makeFile(home.appending(path: "Documents/a.bin"), contents: content)
        let copy = try sandbox.makeFile(home.appending(path: "Downloads/b.bin"), contents: content)
        try sandbox.makeFile(home.appending(path: "Downloads/similaire.bin"), contents: middle)
        try sandbox.makeFile(home.appending(path: "Downloads/petit"), contents: Data("x".utf8))
        try sandbox.makeFile(home.appending(path: "Documents/depot/.git/HEAD"))
        try sandbox.makeFile(home.appending(path: "Documents/depot/c.bin"), contents: content)
        try sandbox.makeFile(home.appending(path: "Documents/projet/node_modules/d.bin"), contents: content)
        try sandbox.makeFile(home.appending(path: "Library/e.bin"), contents: content)
        try FileManager.default.linkItem(at: original, to: home.appending(path: "Documents/lien.bin"))
        try FileManager.default.setAttributes([.creationDate: Date.distantPast], ofItemAtPath: original.path)

        let finder = DuplicateFinder(safety: SafetyGuard(layout: sandbox.layout), minimumSize: 1000)
        let files = await finder.scan(finder.defaultFolders)
        #expect(files.count == 2)
        #expect(files.map(\.isOriginal) == [true, false])
        #expect(files.last?.file.url.path == copy.path)

        let duplicate = try #require(files.last)
        #expect(DuplicateFinder.refused([duplicate], among: files).isEmpty)
        #expect(DuplicateFinder.refused(files, among: files).count == 2)
        try Data("changed".utf8).write(to: files[0].file.url)
        #expect(DuplicateFinder.refused([duplicate], among: files).count == 1)
    }

    @Test func limitsDuplicateFolders() throws {
        let home = sandbox.layout.home
        let finder = DuplicateFinder(safety: SafetyGuard(layout: sandbox.layout))
        let allowed = try sandbox.makeDirectory(home.appending(path: "Pictures/vacances"))
        #expect(try finder.validate(folder: allowed).path == allowed.path)
        let repository = home.appending(path: "Documents/depot")
        try sandbox.makeFile(repository.appending(path: ".git/HEAD"))
        for folder in [home, home.appending(path: "Library"), repository, URL(filePath: "/System")] {
            #expect(throws: DuplicateFinderError.self) { try finder.validate(folder: folder) }
        }
        let tracked = try sandbox.makeFile(repository.appending(path: "photo.bin"))
        #expect(throws: SafetyViolation.protectedEntry) {
            try SafetyGuard(layout: sandbox.layout).cleanableFile(at: tracked, scope: .duplicate)
        }
    }

    @Test func measuresFolders() async throws {
        let folder = sandbox.layout.home.appending(path: "mesure")
        try sandbox.makeFile(folder.appending(path: "gros/a"), contents: Data(count: 3_000_000))
        try sandbox.makeFile(folder.appending(path: "b"), contents: Data(count: 2_000_000))
        try sandbox.makeFile(folder.appending(path: "petit"), contents: Data(count: 100))
        try FileManager.default.createSymbolicLink(at: folder.appending(path: "lien"), withDestinationURL: URL(filePath: "/System"))
        let scan = try await DiskScanner().scan(folder)
        #expect(scan.unreadableCount == 0)
        #expect(scan.root.children.map(\.name) == ["gros", "b", "petit"])
        #expect(scan.root.children.last?.kind == .file)
        #expect(scan.root.size == FileInspector.size(of: folder))
        for index in 0 ..< 50 { try sandbox.makeFile(folder.appending(path: "nombreux/\(index)"), contents: Data(count: 1_500_000)) }
        #expect(try await DiskScanner().scan(folder).root.children.first?.children.last?.kind == .remainder(count: 10))
        #expect(scan.root.size == scan.root.children.reduce(0) { $0 + $1.size })
        await #expect(throws: DiskScannerError.self) { try await DiskScanner().scan(folder.appending(path: "absent")) }
    }

    @Test func ignoresSpecialFilesWhileMeasuring() async throws {
        let folder = sandbox.layout.home.appending(path: "mesure")
        try sandbox.makeFile(folder.appending(path: "a"), contents: Data(count: 2_000_000))
        #expect(mkfifo(folder.appending(path: "tube").path, 0o600) == 0)
        try FileManager.default.createSymbolicLink(at: folder.appending(path: "boucle"), withDestinationURL: folder)
        try FileManager.default.createSymbolicLink(at: folder.appending(path: "casse"), withDestinationURL: folder.appending(path: "absent"))
        let scan = try await DiskScanner().scan(folder)
        #expect(scan.root.size == FileInspector.size(of: folder))
        #expect(scan.unreadableCount == 0)
    }

    @Test func sortsTheDiskByCategory() async throws {
        let sizes = [
            "Applications/Demo.app/a": 3_000_000, "Users/test/Documents/b": 2_000_000, "Users/test/Pictures/c": 2_000_000,
            "Users/test/Library/d": 5_000_000, "Users/test/Dev/e": 4_000_000, "Users/test/Applications/f": 1_000_000,
        ]
        for (path, size) in sizes { try sandbox.makeFile(sandbox.layout.root.appending(path: path), contents: Data(count: size)) }
        let applications = try await DiskScanner().scan(sandbox.layout.root.appending(path: "Applications"))
        let home = try await DiskScanner().scan(sandbox.layout.home)
        let measured = applications.root.size + home.root.size
        let capacity = VolumeCapacity(total: measured + 9_000_000, available: 6_000_000, purgeable: 0)
        let breakdown = StorageBreakdown(applications: applications, home: home, capacity: capacity)
        #expect(breakdown.parts.map(\.category) == [.applications, .personalFiles, .applicationData, .otherFolders, .remainder])
        #expect(breakdown.parts.last?.size == 3_000_000)
        #expect(breakdown.parts.reduce(0) { $0 + $1.size } == measured + 3_000_000)
        #expect(!breakdown.isPartial)
        let full = VolumeCapacity(total: 10, available: 0, purgeable: 0)
        #expect(StorageBreakdown(applications: applications, home: home, capacity: full).parts.last?.category == .otherFolders)
    }

    @Test func keepsOneCapacitySamplePerDay() async throws {
        let history = CapacityHistory(layout: sandbox.layout)
        let capacity = VolumeCapacity(total: 100, available: 40, purgeable: 0)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let day = Date(timeIntervalSince1970: 1_700_000_000)
        for offset in [0, 60, 86400] { try await history.record(capacity, at: day.addingTimeInterval(TimeInterval(offset)), calendar: calendar) }
        #expect(await history.samples().map(\.date) == [day, day.addingTimeInterval(86400)])
        try await history.removeAll()
        #expect(await history.samples().isEmpty)
        try await history.removeAll()
    }

    @Test func measuresLockedFoldersAsAdministrator() async throws {
        let folder = sandbox.layout.home.appending(path: "mesure")
        let locked = ["privé/l'un", "privé/deux", "privé/vide"].map { folder.appending(path: $0) }
        try sandbox.makeFile(folder.appending(path: "a"), contents: Data(count: 2_000_000))
        for url in locked { try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true) }
        for url in locked { try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: url.path) }
        defer { for url in locked { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path) } }

        let runner = RecordingRunner { command in
            #expect(command.arguments.contains { $0.contains("'/usr/bin/du' '-s' '-k' '--'") && $0.contains(#"l'\''un"#) })
            return CommandResult(output: Data("5000\t\(locked[0].path)\r9000\t/ailleurs\r0\t\(locked[2].path)\n".utf8))
        }
        let scanner = DiskScanner(runner: runner)
        let scan = try await scanner.scan(folder)
        #expect(scan.lockedCount == 3)
        #expect(scan.protectedCount == 0)
        #expect(scan.root.children.map(\.isMeasured) == [true, false])
        #expect(scan.root.children.last?.children.map(\.isMeasured) == [false, false, false])

        let complete = try await scanner.measureLockedFolders(of: scan)
        #expect(complete.lockedCount == 0)
        #expect(complete.protectedCount == 1)
        #expect(complete.root.size == scan.root.size + 5_120_000)
        #expect(complete.root.children.map(\.name) == ["privé", "a"])
        #expect(complete.root.children.first?.children.map(\.name) == ["l'un"])
        #expect(try await scanner.measureLockedFolders(of: complete).root == complete.root)
        #expect(runner.commands.count == 1)
    }

    @Test func fillsTreemapWithoutOverlap() {
        let bounds = CGRect(x: 0, y: 0, width: 300, height: 200)
        let sizes = [60.0, 25, 10, 4, 1]
        let rectangles = TreemapLayout.rectangles(for: sizes, in: bounds)
        #expect(rectangles.count == sizes.count)
        for (size, rectangle) in zip(sizes, rectangles) {
            #expect(abs(rectangle.width * rectangle.height - size * 600) < 0.01)
            #expect(bounds.insetBy(dx: -0.01, dy: -0.01).contains(rectangle))
        }
        for (index, first) in rectangles.enumerated() {
            for second in rectangles[(index + 1)...] {
                let overlap = first.intersection(second)
                #expect(overlap.isNull || overlap.width * overlap.height < 0.01)
            }
        }
        #expect(TreemapLayout.rectangles(for: [], in: bounds).isEmpty)
        #expect(TreemapLayout.rectangles(for: [0], in: bounds) == [.zero])
    }

    @Test(arguments: [UTType.jpeg, .png, .heic, .tiff])
    func removesPersonalMetadata(type: UTType) throws {
        let photo = try makePhoto(type)
        #expect(setxattr(photo.path, "com.apple.quarantine", "0081", 4, 0, 0) == 0)
        let before = try Data(contentsOf: photo)
        let cleaner = MetadataCleaner()
        let report = try cleaner.inspect(photo)
        #expect(report.isContentExamined)
        #expect(report.findings.contains(.location))
        #expect(report.findings.contains(.date))
        #expect(report.findings.contains(.device))
        #expect(report.attributes.contains("com.apple.quarantine"))

        let copy = try cleaner.makeCleanCopy(of: photo)
        let result = try cleaner.inspect(copy)
        #expect(result.findings.isEmpty)
        #expect(result.isClean)
        #expect(try Data(contentsOf: photo) == before)
        let source = try #require(CGImageSourceCreateWithURL(copy as CFURL, nil))
        let properties = try #require(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
        #expect(properties[kCGImagePropertyOrientation] as? Int == 6)
        #expect(properties[kCGImagePropertyPixelWidth] as? Int == 64)
        #expect(try cleaner.makeCleanCopy(of: photo) != copy)
    }

    @Test func dropsDataHiddenAfterImage() throws {
        let photo = try makePhoto(.jpeg)
        let image = try Data(contentsOf: photo)
        let marker = Data("donnees-cachees".utf8)
        try (image + image + marker).write(to: photo)
        let copy = try Data(contentsOf: try MetadataCleaner().makeCleanCopy(of: photo))
        #expect(copy.range(of: marker) == nil)
        #expect(copy.range(of: Data("Acme".utf8)) == nil)
        #expect(copy.suffix(2) == Data([0xFF, 0xD9]))
    }

    @Test(arguments: [[], [0xFF], [0xFF, 0xD8, 0xFF, 0xE1, 0xFF, 0xFF, 0x00], [0xFF, 0xD8, 0xFF, 0xDA, 0x00, 0x02, 0x01, 0xFF]] as [[UInt8]])
    func refusesTruncatedJPEG(bytes: [UInt8]) {
        #expect(JPEGFile(contents: Data(bytes)).mainImage() == nil)
    }

    @Test func copiesDocumentsAndRefusesPrograms() throws {
        let cleaner = MetadataCleaner()
        let folder = sandbox.layout.home.appending(path: "Downloads")
        let document = try sandbox.makeFile(folder.appending(path: "notes.txt"))
        #expect(setxattr(document.path, "com.apple.metadata:kMDItemWhereFroms", "x", 1, 0, 0) == 0)
        let copy = try cleaner.makeCleanCopy(of: document)
        #expect(try Data(contentsOf: copy) == Data(contentsOf: document))
        #expect(try !cleaner.inspect(copy).attributes.contains("com.apple.metadata:kMDItemWhereFroms"))

        let program = try sandbox.makeFile(folder.appending(path: "outil.txt"))
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: program.path)
        for name in ["app.dmg", "archive.zip", "install.pkg", "script.sh", "animation.gif"] { try sandbox.makeFile(folder.appending(path: name)) }
        for name in ["app.dmg", "archive.zip", "install.pkg", "script.sh", "animation.gif", "outil.txt", "absent.txt"] {
            #expect(throws: MetadataError.self) { try cleaner.makeCleanCopy(of: folder.appending(path: name)) }
        }
    }

    private func makePhoto(_ type: UTType) throws -> URL {
        let space = try #require(CGColorSpace(name: CGColorSpace.displayP3))
        let context = try #require(CGContext(
            data: nil, width: 64, height: 32, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ))
        let image = try #require(context.makeImage())
        let url = sandbox.layout.home.appending(path: "photo.\(try #require(type.preferredFilenameExtension))")
        let destination = try #require(CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, [
            kCGImagePropertyOrientation: 6,
            kCGImagePropertyGPSDictionary: [kCGImagePropertyGPSLatitude: 48.8, kCGImagePropertyGPSLatitudeRef: "N", kCGImagePropertyGPSLongitude: 2.3, kCGImagePropertyGPSLongitudeRef: "E"],
            kCGImagePropertyExifDictionary: [kCGImagePropertyExifDateTimeOriginal: "2024:01:01 10:00:00", kCGImagePropertyExifLensModel: "Lens"],
            kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFMake: "Acme", kCGImagePropertyTIFFModel: "Cam"],
        ] as CFDictionary)
        #expect(CGImageDestinationFinalize(destination))
        return url
    }
}
