import Foundation
@testable import NucleusCore
import Testing
import TestSupport

@Suite struct ArchiveTests {
    private static let root = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../..").standardizedFileURL
    private static let sevenZip = root.appending(path: ".build/7zip/7zz")
    private static let isToolAvailable = FileManager.default.isExecutableFile(atPath: sevenZip.path)
    private static let rar = "UmFyIRoHAM+QcwAADQAAAAAAAACEUnQgkDIAFAAAABQAAAADQqLIvrd22j4UMAgApIEAAHRlc3QudHh0gAi3dto+t3baPnRlc3QgdGV4dCBkb2N1bWVudA0KnS90IJAyAAgAAAAIAAAAA3tEybbRTNg+FDAIAP+hAAB0ZXN0bGlua8AI0UzYPlBf2j50ZXN0LnR4dM3gdCCQOgAUAAAAFAAAAANCosi+Y3faPhQwEACkgQAAdGVzdGRpclx0ZXN0LnR4dMDMY3faPmN32j50ZXN0IHRleHQgZG9jdW1lbnQNCqHIdOCQMQAAAAAAAAAAAAMAAAAAY3faPhQwBwDtQQAAdGVzdGRpcsDMY3faPmR32j7m53TgkDYAAAAAAAAAAAADAAAAAJ2r1T4UMAwA7UEAAHRlc3RlbXB0eWRpcoDMnavVPsVd2j7EPXsAQAcA"

    private let sandbox: Sandbox
    private let folder: URL
    private let destination: URL
    private let service = ArchiveService(sevenZip: sevenZip)

    init() throws {
        sandbox = try Sandbox()
        folder = sandbox.layout.home.appending(path: "Téléchargements d'été")
        destination = sandbox.layout.home.appending(path: "Sortie")
        for url in [folder, destination] { try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true) }
    }

    private func makeSource() throws -> URL {
        let source = folder.appending(path: "pro*jet [1]")
        try sandbox.makeFile(source.appending(path: "sous dossier/été.txt"), contents: Data("été".utf8))
        try sandbox.makeFile(source.appending(path: "-option.txt"))
        try sandbox.makeFile(source.appending(path: "@liste.txt"))
        try sandbox.makeFile(source.appending(path: "outil.sh"))
        try sandbox.makeFile(source.appending(path: ".DS_Store"))
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: source.appending(path: "outil.sh").path)
        try FileManager.default.createSymbolicLink(atPath: source.appending(path: "lien").path, withDestinationPath: "sous dossier/été.txt")
        return source
    }

    private func recipe(_ format: ArchiveFormat, password: String? = nil) -> ArchiveRecipe {
        var recipe = ArchiveRecipe(name: "Mon archive", format: format)
        recipe.password = password
        return recipe
    }

    private func makeEvilTape(_ members: [(name: String, type: UInt8, link: String, mode: String)]) throws -> URL {
        var data = Data()
        for member in members {
            var header = [UInt8](repeating: 0, count: 512)
            func set(_ text: String, at offset: Int) { for (index, byte) in text.utf8.enumerated() { header[offset + index] = byte } }
            set(member.name, at: 0)
            set(member.mode, at: 100)
            set("0000000", at: 108)
            set("0000000", at: 116)
            set("00000000001", at: 136)
            set(member.type == UInt8(ascii: "0") ? "00000000001" : "00000000000", at: 124)
            set("        ", at: 148)
            header[156] = member.type
            set(member.link, at: 157)
            set("ustar", at: 257)
            set("00", at: 263)
            set(String(format: "%06o", header.reduce(0) { $0 + Int($1) }) + "\0 ", at: 148)
            data += Data(header)
            if member.type == UInt8(ascii: "0") { data += Data([120] + [UInt8](repeating: 0, count: 511)) }
        }
        return try sandbox.makeFile(folder.appending(path: "piège.tar"), contents: data + Data(count: 1024))
    }

    @Test(.enabled(if: isToolAvailable), arguments: ArchiveFormat.allCases)
    func createsAndExtractsEveryFormat(format: ArchiveFormat) async throws {
        let source = try makeSource()
        let progress = WorkProgress()
        let archive = try #require(await service.create(recipe(format), from: [source], in: folder, progress: progress).first)
        #expect(archive.lastPathComponent == "Mon archive.\(format.rawValue)")

        let listing = try await service.open(archive)
        #expect(listing.fileCount == 5)
        #expect(listing.contents(of: "").map(\.name) == ["pro*jet [1]"])
        #expect(!listing.isEncrypted)
        #expect(listing.node("pro*jet [1]/.DS_Store") == nil)
        #expect(listing.concerns.map(\.kind) == [.programs])

        let result = try await service.extract(listing, to: destination, progress: progress)
        #expect(result.problems.isEmpty)
        #expect(result.url == destination.appending(path: "pro*jet [1]"))
        #expect(try String(contentsOf: result.url.appending(path: "sous dossier/été.txt"), encoding: .utf8) == "été")
        #expect(FileManager.default.isExecutableFile(atPath: result.url.appending(path: "outil.sh").path))
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: result.url.appending(path: "lien").path) == "sous dossier/été.txt")

        let second = try await service.extract(listing, to: destination)
        #expect(second.url.lastPathComponent == "pro*jet [1] 2")
        try await service.test(listing.archive, progress: progress)
    }

    @Test(.enabled(if: isToolAvailable), arguments: [ArchiveFormat.zip, .sevenZip, .xzTape])
    func extractsOnlyTheSelection(format: ArchiveFormat) async throws {
        let archive = try #require(await service.create(recipe(format), from: [makeSource()], in: folder).first)
        let listing = try await service.open(archive)
        let selection: Set = ["pro*jet [1]/sous dossier", "pro*jet [1]/@liste.txt", "pro*jet [1]/-option.txt"]
        let result = try await service.extract(listing, selection: selection, to: destination)
        #expect(Set(FileInspector.children(of: result.url).map(\.lastPathComponent)) == ["sous dossier", "@liste.txt", "-option.txt"])
        await #expect(throws: ArchiveError.nothingSelected) { try await service.extract(listing, selection: ["absent"], to: destination) }
    }

    @Test(.enabled(if: isToolAvailable), arguments: [ArchiveFormat.zip, .sevenZip])
    func protectsWithAPassword(format: ArchiveFormat) async throws {
        let password = format == .zip ? "cle \"d'ete\" $1" : "clé \"d'été\" $1"
        let archive = try #require(await service.create(recipe(format, password: password), from: [makeSource()], in: folder).first)
        if format == .sevenZip {
            await #expect(throws: ArchiveError.passwordRequired) { try await service.open(archive) }
            await #expect(throws: ArchiveError.wrongPassword) { try await service.open(archive, password: "autre") }
        }
        let listing = try await service.open(archive, password: password)
        #expect(listing.isEncrypted)
        await #expect(throws: ArchiveError.passwordRequired) { try await service.extract(listing, to: destination) }
        await #expect(throws: ArchiveError.wrongPassword) { try await service.extract(listing, password: "autre", to: destination) }
        await #expect(throws: ArchiveError.wrongPassword) { try await service.extract(listing, password: "é", to: destination) }
        #expect(FileInspector.children(of: destination).isEmpty)
        #expect(try await service.extract(listing, password: password, to: destination).fileCount == 5)
        await #expect(throws: ArchiveError.wrongPassword) { try await service.test(listing.archive, password: "autre") }
    }

    @Test(.enabled(if: isToolAvailable)) func splitsAndJoinsVolumes() async throws {
        let source = try sandbox.makeFile(folder.appending(path: "données.bin"), contents: Data((0 ..< 60000).map { _ in UInt8.random(in: 0 ... 255) }))
        var recipe = recipe(.sevenZip)
        recipe.volumeSize = 25000
        let parts = try await service.create(recipe, from: [source], in: folder)
        #expect(parts.map(\.pathExtension) == ["001", "002", "003"])
        let listing = try await service.open(parts[1])
        #expect(listing.archive.url.lastPathComponent == parts[0].lastPathComponent)
        #expect(listing.archive.baseName == "Mon archive")
        let result = try await service.extract(listing, to: destination)
        #expect(try Data(contentsOf: result.url) == Data(contentsOf: source))
        #expect(try await service.create(recipe, from: [source], in: folder).first?.lastPathComponent == "Mon archive 2.7z.001")
        try FileManager.default.removeItem(at: parts[2])
        await #expect(throws: ArchiveError.self) { try await service.open(parts[0]) }
    }

    @Test(.enabled(if: isToolAvailable)) func neverWritesOutsideTheDestination() async throws {
        let file = UInt8(ascii: "0")
        let link = UInt8(ascii: "2")
        let archive = try makeEvilTape([
            ("../dehors.txt", file, "", "0000644"), ("/absolu.txt", file, "", "0000644"), ("ok.txt", file, "", "0004755"),
            ("lien", link, "/tmp", "0000777"), ("lien/travers.txt", file, "", "0000644"), ("dossier/remonte", link, "../../secret", "0000777"),
            ("dossier/voisin", link, "../ok.txt", "0000777"), ("tube", UInt8(ascii: "6"), "", "0000644"), ("dur", UInt8(ascii: "1"), "/etc/hosts", "0000644"),
        ])
        let listing = try await service.open(archive)
        #expect(listing.concerns.first { $0.kind == .escapingLinks }?.items.sorted() == ["dossier/remonte", "lien"])
        let result = try await service.extract(listing, to: destination)
        #expect(result.url.lastPathComponent == "piège")
        #expect(FileInspector.children(of: destination) == [result.url])
        #expect(!FileInspector.exists(result.url.appending(path: "lien").path))
        #expect(!FileInspector.exists(result.url.appending(path: "dossier/remonte").path))
        #expect(!FileInspector.exists(result.url.appending(path: "tube").path))
        #expect(!FileInspector.exists(result.url.appending(path: "dur").path))
        #expect(FileInspector.kind(of: result.url.appending(path: "dossier/voisin").path) == .symbolicLink)
        let permissions = try FileManager.default.attributesOfItem(atPath: result.url.appending(path: "ok.txt").path)[.posixPermissions] as? Int
        #expect(permissions == 0o755)
        #expect(result.problems.contains { $0.url.path == "/lien" })
        #expect(!FileInspector.exists(sandbox.layout.home.appending(path: "dehors.txt").path))
    }

    @Test(.enabled(if: isToolAvailable), arguments: [ArchiveFormat.zip, .gzipTape])
    func copiesTheQuarantineMark(format: ArchiveFormat) async throws {
        let mark = "0083;00000000;Safari;"
        let source = try makeSource()
        try FileManager.default.setAttributes([.posixPermissions: 0o444], ofItemAtPath: source.appending(path: "@liste.txt").path)
        let archive = try #require(await service.create(recipe(format), from: [source], in: folder).first)
        #expect(QuarantineRecord.write(Array(mark.utf8), to: archive.path))
        let result = try await service.extract(service.open(archive), to: destination)
        for name in ["", "outil.sh", "@liste.txt", "sous dossier", "sous dossier/été.txt"] {
            let url = name.isEmpty ? result.url : result.url.appending(path: name)
            #expect(QuarantineRecord.value(of: url).map { String(decoding: $0, as: UTF8.self) }?.hasPrefix("0083;00000000;Safari") == true, "\(name)")
        }
    }

    @Test(.enabled(if: isToolAvailable)) func readsRARAndFinderArchives() async throws {
        let rar = try sandbox.makeFile(folder.appending(path: "ancien.rar"), contents: #require(Data(base64Encoded: Self.rar)))
        let listing = try await service.open(rar)
        #expect(listing.node("testdir/test.txt")?.kind == .file)
        #expect(try await service.extract(listing, to: destination).problems.isEmpty)

        let source = try makeSource()
        #expect(setxattr(source.appending(path: "@liste.txt").path, "com.test.label", "x", 1, 0, 0) == 0)
        let zip = folder.appending(path: "finder.zip")
        let arguments = ["-c", "-k", "--sequesterRsrc", "--keepParent", source.path, zip.path]
        #expect(try await ProcessRunner().run(Command(executable: URL(filePath: "/usr/bin/ditto"), arguments: arguments)).status == 0)
        let finder = try await service.open(zip)
        #expect(finder.contents(of: "").map(\.name) == [source.lastPathComponent])
        let result = try await service.extract(finder, to: destination)
        #expect(getxattr(result.url.appending(path: "@liste.txt").path, "com.test.label", nil, 0, 0, 0) == 1)
    }

    @Test(.enabled(if: isToolAvailable)) func explainsWhatCannotBeOpened() async throws {
        let text = try sandbox.makeFile(folder.appending(path: "texte.zip"), contents: Data("ceci n'est pas une archive".utf8))
        await #expect(throws: ArchiveError.unsupported) { try await service.open(text) }
        await #expect(throws: ArchiveError.unsupported) { try await service.open(folder) }
        let tape = try sandbox.makeFile(folder.appending(path: "texte.tar.gz"), contents: Data("ceci n'est pas une archive".utf8))
        await #expect(throws: ArchiveError.unsupported) { try await service.open(tape) }
        await #expect(throws: ArchiveError.missingTool) { try await ArchiveService(sevenZip: folder.appending(path: "absent")).open(text) }

        let archive = try #require(await service.create(recipe(.zip), from: [makeSource()], in: folder).first)
        var data = try Data(contentsOf: archive)
        let position = try #require(data.range(of: Data("contenu".utf8))).lowerBound
        data[position] = 0
        try data.write(to: archive)
        await #expect(throws: ArchiveError.damaged) { try await service.test(ArchiveFile(archive)) }
        let result = try await service.extract(service.open(archive), to: destination)
        #expect(result.problems.count == 1)
    }

    @Test(.enabled(if: isToolAvailable)) func previewsOneFileAndCleansUp() async throws {
        let archive = try #require(await service.create(recipe(.sevenZip), from: [makeSource()], in: folder).first)
        let listing = try await service.open(archive)
        let preview = try await service.preview(#require(listing.node("pro*jet [1]/sous dossier/été.txt")), of: listing)
        #expect(try String(contentsOf: preview.file, encoding: .utf8) == "été")
        await preview.remove()
        #expect(!FileInspector.exists(preview.file.path))
    }

    @Test(.enabled(if: isToolAvailable), arguments: [ArchiveFormat.sevenZip, .xzTape])
    func leavesNothingBehindWhenInterrupted(format: ArchiveFormat) async throws {
        let content = Data((0 ..< 5_000_000).map { UInt8(truncatingIfNeeded: $0 &* $0 >> 7) })
        let source = try sandbox.makeFile(folder.appending(path: "gros.bin"), contents: Data((0 ..< 16).map { _ in content }.joined()))
        var recipe = recipe(format)
        recipe.level = .maximum
        let task = Task { [recipe, service, destination] in try await service.create(recipe, from: [source], in: destination) }
        try await Task.sleep(for: .milliseconds(150))
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(FileInspector.children(of: destination).isEmpty)
    }

    @Test(.enabled(if: isToolAvailable)) func keepsTheToolInsideItsSandbox() async throws {
        let secret = try sandbox.makeFile(folder.appending(path: "secret.txt"))
        let tool = ArchiveTool(sevenZip: Self.sevenZip, runner: ProcessRunner())
        let outside = destination.appending(path: "dehors.7z")
        for (readable, target) in [([URL](), folder.appending(path: "a.7z")), ([secret], outside)] {
            let command = try tool.command(tool.sevenZip, ["a", target.path, "--", secret.path], reading: readable, writing: folder.appending(path: "vide"))
            #expect(try await tool.run(command).status != 0)
            #expect(!FileInspector.exists(target.path))
        }
        #expect(ArchiveTool.profile(readableCount: 1, listedCount: 0, isWritable: true).contains("(deny network*)"))
    }

    @Test(.enabled(if: isToolAvailable), arguments: [ArchiveFormat.zip, .gzipTape])
    func neverLeavesAFileOutSilently(format: ArchiveFormat) async throws {
        let source = try makeSource()
        let locked = source.appending(path: "outil.sh")
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: locked.path)
        await #expect(throws: ArchiveError.unreadable("outil.sh")) { try await service.create(recipe(format), from: [source], in: destination) }
        #expect(FileInspector.children(of: destination).isEmpty)
    }

    @Test func refusesInvalidRecipes() async throws {
        let source = try makeSource()
        let other = try sandbox.makeFile(destination.appending(path: "PRO*JET [1]"))
        await #expect(throws: ArchiveError.duplicateName("PRO*JET [1]")) { try await service.create(recipe(.zip), from: [source, other], in: folder) }
        await #expect(throws: ArchiveError.nothingSelected) { try await service.create(recipe(.zip), from: [], in: folder) }
        await #expect(throws: ArchiveError.invalidPassword) { try await service.create(recipe(.zip, password: "a\nb"), from: [source], in: folder) }
        await #expect(throws: ArchiveError.invalidZIPPassword) { try await service.create(recipe(.zip, password: "é"), from: [source], in: folder) }
        for name in ["", " ", "../a", ".cache", "a/b"] {
            #expect(throws: ArchiveError.invalidName) { try service.plannedArchive(ArchiveRecipe(name: name), in: folder) }
        }
    }

    @Test func neverPutsThePasswordInTheArguments() async throws {
        let archive = try sandbox.makeFile(folder.appending(path: "a.7z"))
        let runner = RecordingRunner { _ in CommandResult(output: Data("Path = a.txt\nSize = 1\nEncrypted = +\n".utf8)) }
        let listing = try await ArchiveService(sevenZip: URL(filePath: "/bin/ls"), runner: runner).open(archive, password: "secret")
        #expect(listing.isEncrypted)
        #expect(runner.commands.allSatisfy { !$0.arguments.contains { $0.contains("secret") } && $0.input == Data("secret\nsecret\n".utf8) })
        #expect(runner.commands.allSatisfy { $0.timeout != nil && $0.executable.path == "/usr/bin/sandbox-exec" })
    }

    @Test(arguments: [
        ("a.zip", "a"), ("a.tar.gz", "a"), ("photos.part1.rar", "photos"), ("a.7z.001", "a"), ("a.b.tgz", "a.b"), (".zip", ".zip"),
    ])
    func namesTheFolderAfterTheArchive(name: String, expected: String) {
        #expect(ArchiveFile(folder.appending(path: name)).baseName == expected)
    }

    @Test func offersOnlyWhatSuitsTheFilesChosenInTheFinder() {
        let (archive, photo, album) = (folder.appending(path: "a.zip"), folder.appending(path: "b.jpg"), URL(filePath: "/album/", directoryHint: .isDirectory))
        #expect(FinderService.allCases.allSatisfy { !$0.accepts([]) })
        #expect(FinderService.extract.accepts([archive]) && !FinderService.extract.accepts([archive, photo]))
        #expect(FinderService.compress.accepts([photo, album]))
        #expect(FinderService.removeMetadata.accepts([photo]) && !FinderService.removeMetadata.accepts([photo, album]))
    }

    @Test func findsTheVolumesInOrder() throws {
        for name in ["f.rar", "f.r00", "f.r01", "p.part1.rar", "p.part2.rar", "p.part10.rar", "z.zip", "z.z01", "autre.rar"] {
            try sandbox.makeFile(folder.appending(path: name))
        }
        #expect(ArchiveFile(folder.appending(path: "f.r01")).volumes.map(\.lastPathComponent) == ["f.rar", "f.r00", "f.r01"])
        #expect(ArchiveFile(folder.appending(path: "p.part10.rar")).volumes.map(\.lastPathComponent) == ["p.part1.rar", "p.part2.rar", "p.part10.rar"])
        #expect(ArchiveFile(folder.appending(path: "z.z01")).url.lastPathComponent == "z.zip")
        #expect(ArchiveFile(folder.appending(path: "autre.rar")).volumes.count == 1)
    }

    @Test(arguments: [
        ("a", 0, true), ("../a", 1, true), ("../a", 0, false), ("/tmp", 5, false), ("a/../../b", 5, false), ("a", -1, false), ("./../a", 1, true),
    ])
    func acceptsOnlyLinksThatStayInside(target: String, parents: Int, expected: Bool) {
        #expect(ArchiveLink.staysInside(target, allowedParents: parents) == expected)
    }

    @Test(arguments: [("facture.pdf.exe", true), ("facture.pdf     .command", true), ("a\u{202E}txt.exe", true), ("outil.sh", false), ("photo.jpg", false)])
    func recognizesDisguisedNames(name: String, expected: Bool) {
        #expect(ArchiveConcern.isDisguised(name) == expected)
    }

    @Test func describesAnArchive() {
        let archive = ArchiveFile(folder.appending(path: "a.zip"))
        let listing = ArchiveListing(archive: archive, entries: [
            ArchiveEntry(path: "a/b/c.txt", kind: .file, size: 10, packedSize: 4), ArchiveEntry(path: "a", kind: .folder, size: 0),
            ArchiveEntry(path: "../d", kind: .file, size: 5), ArchiveEntry(path: "__MACOSX/a/._c.txt", kind: .file, size: 100),
            ArchiveEntry(path: "Outil.app/Contents/run.sh", kind: .file, size: 1), ArchiveEntry(path: "Outil.app", kind: .folder, size: 0),
        ])
        #expect(listing.size == 16)
        #expect(listing.node("a")?.size == 10)
        #expect(listing.node("a/b")?.kind == .folder)
        #expect(listing.contents(of: "a").map(\.id) == ["a/b"])
        #expect(listing.search("C.TXT").map(\.id) == ["a/b/c.txt"])
        #expect(listing.concerns.first { $0.kind == .outsidePaths }?.items == ["../d"])
        #expect(listing.concerns.first { $0.kind == .programs }?.items == ["Outil.app"])
        #expect(listing.entries(in: ["a"]).count == 2)
    }

    @Test func readsTapeNames() {
        let entries = ArchiveParser.tapeEntries("#mtree\n./d/e\\314\\201\\040b.txt time=12.5 type=file size=2\n./l time=1.0 type=link link=a\\040b\n")
        #expect(entries.map(\.path) == ["d/é b.txt", "l"])
        #expect(entries[0].size == 2 && entries[0].modification == Date(timeIntervalSince1970: 12.5))
        #expect(entries[1].kind == .link && entries[1].linkTarget == "a b")
    }
}
