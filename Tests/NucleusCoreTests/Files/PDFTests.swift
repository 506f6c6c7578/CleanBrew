import CoreGraphics
import Foundation
import ImageIO
@testable import NucleusCore
import Testing
import TestSupport
import UniformTypeIdentifiers

@Suite struct PDFTests {
    private let sandbox: Sandbox
    private let cleaner = MetadataCleaner()

    init() throws { sandbox = try Sandbox() }

    private func file(_ contents: Data) throws -> URL {
        try sandbox.makeFile(sandbox.layout.home.appending(path: "Documents/\(UUID().uuidString).pdf"), contents: contents)
    }

    private func document(_ objects: [String], trailer: String = "", streams: [Int: Data] = [:]) -> Data {
        var result = Data("%PDF-1.4\n".utf8)
        var offsets: [Int] = []
        for (index, object) in objects.enumerated() {
            offsets.append(result.count)
            result.append(Data("\(index + 1) 0 obj\n\(object)\n".utf8))
            if let stream = streams[index + 1] { result.append(Data("stream\n".utf8) + stream + Data("\nendstream\n".utf8)) }
            result.append(Data("endobj\n".utf8))
        }
        let table = offsets.map { String(format: "%010d 00000 n \n", $0) }.joined()
        let start = result.count
        result.append(Data("xref\n0 \(objects.count + 1)\n0000000000 65535 f \n\(table)trailer\n<</Size \(objects.count + 1)/Root 1 0 R\(trailer)>>\nstartxref\n\(start)\n%%EOF\n".utf8))
        return result
    }

    private func simple(catalog: String = "", trailer: String = "", others: [String] = []) -> Data {
        document(["<</Type/Catalog/Pages 2 0 R\(catalog)>>", "<</Type/Pages/Kids[3 0 R]/Count 1>>", "<</Type/Page/Parent 2 0 R/MediaBox[0 0 200 200]>>"] + others, trailer: trailer)
    }

    private func quartzDocument(_ options: [CFString: Any]) throws -> URL {
        let url = try file(Data())
        var page = CGRect(x: 0, y: 0, width: 200, height: 200)
        let context = try #require(CGContext(url as CFURL, mediaBox: &page, options as CFDictionary))
        for _ in 0 ..< 2 {
            context.beginPDFPage(nil)
            context.fill(CGRect(x: 10, y: 10, width: 50, height: 50))
            context.endPDFPage()
        }
        context.closePDF()
        return url
    }

    private func photo() throws -> Data {
        let context = try #require(CGContext(
            data: nil, width: 32, height: 32, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ))
        let result = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(result, UTType.jpeg.identifier as CFString, 1, nil))
        let position: [CFString: Any] = [kCGImagePropertyGPSLatitude: 48.8, kCGImagePropertyGPSLatitudeRef: "N"]
        CGImageDestinationAddImage(destination, try #require(context.makeImage()), [kCGImagePropertyGPSDictionary: position] as CFDictionary)
        #expect(CGImageDestinationFinalize(destination))
        return result as Data
    }

    @Test func removesWhatTheDocumentSaysAboutItself() throws {
        let original = try quartzDocument([kCGPDFContextAuthor: "Alice", kCGPDFContextTitle: "Secret", kCGPDFContextCreator: "Acme", kCGPDFContextKeywords: ["prive"]])
        let before = try Data(contentsOf: original)
        let report = try cleaner.inspect(original)
        #expect(report.isContentExamined)
        #expect(report.findings == [.date, .software, .author, .description])

        let copy = try cleaner.makeCleanCopy(of: original)
        #expect(try cleaner.inspect(copy).isClean)
        #expect(try Data(contentsOf: original) == before)
        let document = try #require(CGPDFDocument(copy as CFURL))
        #expect(document.numberOfPages == 2)
        #expect(document.info == nil)
        #expect(document.page(at: 1)?.getBoxRect(.mediaBox) == CGRect(x: 0, y: 0, width: 200, height: 200))
        #expect(try cleaner.inspect(try cleaner.makeCleanCopy(of: copy)).isClean)
    }

    @Test func removesPersonalDataInsideThePagesAndKeepsTheRest() throws {
        let packet = Data("""
        <x:xmpmeta xmlns:x="adobe:ns:meta/"><rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#"><rdf:Description rdf:about="" \
        xmlns:dc="http://purl.org/dc/elements/1.1/"><dc:creator><rdf:Seq><rdf:li>Alice</rdf:li></rdf:Seq></dc:creator></rdf:Description></rdf:RDF></x:xmpmeta>
        """.utf8)
        let image = try photo()
        let url = try file(document([
            "<</Type/Catalog/Pages 2 0 R/Meta#64ata 4 0 R/PieceInfo<</Acme<</LastModified(D:2024)>>>>/Lang(fr)>>",
            "<</Type/Pages/Kids[3 0 R]/Count 1>>",
            "<</Type/Page/Parent 2 0 R/MediaBox[0 0 200 200]/LastModified(D:2024)/Annots[5 0 R 6 0 R 7 0 R]/Resources<</XObject<</Metadata 8 0 R>>>>>>",
            "<</Type/Metadata/Subtype/XML/Length \(packet.count)>>",
            "<</Type/Annot/Subtype/Text/Rect[0 0 9 9]/T(Alice)/M(D:2024)/Contents(Relire \\) ceci)>>",
            "<</Type/Annot/Subtype/Widget/Rect[0 0 9 9]/FT/Tx/T(champ)>>",
            "<</Type/Annot/Subtype/Link/Rect[0 0 9 9]/A<</S/URI/URI(https://example.com)>>>>",
            "<</Type/XObject/Subtype/Image/Width 32/Height 32/ColorSpace/DeviceRGB/BitsPerComponent 8/Filter/DCTDecode/Length 9 0 R>>",
            "\(image.count)",
        ], streams: [4: packet, 8: image]))
        #expect(try cleaner.inspect(url).findings == [.location, .date, .author, .other])

        let copy = try cleaner.makeCleanCopy(of: url)
        #expect(try cleaner.inspect(copy).isClean)
        let result = try PDFFile(contents: Data(contentsOf: copy))
        func object(_ number: Int) throws -> PDFObject? { try result.object(PDFReference(number: number, generation: 0)) }
        #expect(try object(1)?.node.entries?.map(\.key) == ["Type", "Pages", "Lang"])
        #expect(try object(3)?.node["Resources"]?["XObject"]?["Metadata"]?.reference?.number == 8)
        #expect(try object(4) == nil)
        #expect(try object(5)?.node.entries?.map(\.key) == ["Type", "Subtype", "Rect", "Contents"])
        #expect(try object(6)?.node["T"] != nil)
        #expect(try object(7)?.node["A"]?["URI"] != nil)
        #expect(try object(9) == nil)
        let cleaned = Data(try #require(try object(8)?.contents))
        #expect(cleaned.count < image.count)
        #expect(MetadataCleaner.findings(in: try #require(CGImageSourceCreateWithData(cleaned as CFData, nil))).isEmpty)
    }

    @Test func dropsPreviousVersions() throws {
        var contents = simple(trailer: "/Info 4 0 R", others: ["<</Author(Ancien secret)>>"])
        let previous = try #require(contents.range(of: Data("xref\n".utf8))).lowerBound
        let start = contents.count
        contents.append(Data("4 0 obj\n<<>>\nendobj\n".utf8))
        let table = contents.count
        contents.append(Data("xref\n4 1\n\(String(format: "%010d", start)) 00000 n \ntrailer\n<</Size 5/Root 1 0 R/Info 4 0 R/Prev \(previous)>>\nstartxref\n\(table)\n%%EOF\n".utf8))
        let url = try file(contents)
        #expect(try cleaner.inspect(url).findings == [.previousVersions])
        let copy = try cleaner.makeCleanCopy(of: url)
        #expect(try cleaner.inspect(copy).isClean)
        #expect(try Data(contentsOf: copy).range(of: Data("Ancien".utf8)) == nil)
    }

    @Test func refusesProtectedAndSignedDocuments() throws {
        let encrypted = try quartzDocument([kCGPDFContextUserPassword: "secret", kCGPDFContextOwnerPassword: "secret"])
        let signed = try file(simple(catalog: "/AcroForm<</Fields[4 0 R]>>", others: ["<</FT/Sig/V<</Type/Sig/ByteRange[0 1 2 3]/Contents<00>>>>>"]))
        for (url, expected) in [(encrypted, MetadataError.encrypted), (signed, .signed)] {
            #expect(throws: expected) { try cleaner.inspect(url) }
            #expect(throws: expected) { try cleaner.makeCleanCopy(of: url) }
            #expect(!FileInspector.exists(cleaner.plannedCopy(of: url).path))
        }
    }

    @Test func refusesDamagedDocuments() throws {
        let contents = simple(others: ["<</Length 4>>"])
        #expect(try PDFFile(contents: contents).root.number == 1)
        for count in 0 ..< contents.count - 8 {
            #expect(throws: MetadataError.self) { try PDFSanitizer(contentsOf: try file(Data(contents.prefix(count)))) }
        }
        let nested = String(repeating: "[", count: 5000)
        let loop = "xref\n0 1\n0000000000 65535 f \ntrailer\n<</Root 1 0 R/Prev 9>>\nstartxref\n9\n%%EOF"
        let huge = "xref\n0 999999999999\ntrailer\n<<>>\nstartxref\n9\n%%EOF"
        for text in ["%PDF-1.4\n" + loop, "%PDF-1.4\n" + huge] {
            #expect(throws: MetadataError.unsupportedDocument) { try PDFFile(contents: Data(text.utf8)) }
        }
        #expect(throws: MetadataError.unsupportedDocument) { try cleaner.inspect(try file(simple(catalog: "/Deep \(nested)"))) }
        #expect(throws: MetadataError.unsupportedDocument) { try cleaner.inspect(try file(simple(catalog: "/Bad 99999999999 0 R"))) }
    }

    @Test func limitsDecompressedSize() throws {
        let zeros = Data(count: 1_000_000)
        let compressed = try ZlibStream.compress(zeros)
        #expect(try ZlibStream.decompress(compressed, limit: zeros.count) == zeros)
        #expect(throws: MetadataError.self) { try ZlibStream.decompress(compressed, limit: zeros.count - 1) }
        #expect(throws: MetadataError.self) { try ZlibStream.decompress(compressed.dropLast(20), limit: zeros.count) }
    }

    @Test func saysWhenTheContentsAreNotExamined() throws {
        let text = try sandbox.makeFile(sandbox.layout.home.appending(path: "notes.txt"))
        let report = try cleaner.inspect(text)
        #expect(!report.isContentExamined)
        #expect(!report.isClean)
    }
}
