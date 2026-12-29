import Foundation
@testable import NucleusCore
import Testing

@Suite struct JSONFieldTests {
    @Test func writesStableDocuments() throws {
        let field = JSONField.object(["size": .integer(12), "name": .text("a/b"), "date": JSONField(Date(timeIntervalSince1970: 0)), "owner": JSONField(String?.none)])
        let expected = """
        {
          "date" : "1970-01-01T00:00:00Z",
          "name" : "a/b",
          "owner" : null,
          "size" : 12
        }
        """
        #expect(try field.document() == expected)
        #expect(try JSONDecoder().decode([String].self, from: Data(JSONField.list([]).document().utf8)).isEmpty)
    }

    @Test func hidesTheHomeFolderInTheLog() throws {
        let layout = FileSystemLayout(root: URL(filePath: "/"), home: URL(filePath: "/Users/alex"))
        var record = LogRecord(id: UUID(), date: .now, source: .terminal, category: .cleaning, subject: "/Users/alex/a", isSimulation: false)
        record.entries = [LogRecord.Entry(date: .now, line: LogLine(.removed, "/Users/alex/Library/Caches/b"))]
        #expect(try !record.json(layout: layout).document().contains("alex"))
    }

    @Test func onlyAnalysesOfferJSON() {
        for command in CommandLineCommand.allCases {
            #expect(command.options.contains(.json) == (command.purpose == .analysis && ![.report, .help].contains(command)))
            #expect(command.options.contains(.simulation) == (command.purpose != .analysis))
        }
    }
}
