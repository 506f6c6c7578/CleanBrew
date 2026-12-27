import Foundation

package enum LogReport {
    private static let indentation = "    "

    package static func text(of records: [LogRecord], layout: FileSystemLayout = .system) -> String {
        records.map { text(of: $0, layout: layout) }.joined(separator: "\n")
    }

    private static func text(of record: LogRecord, layout: FileSystemLayout) -> String {
        let labels = [record.source.label, record.category.title].map { String(localized: $0) }
        let mode = record.isSimulation ? [String(localized: "Simulation")] : []
        let title = [timestamp(record.date)] + labels + [record.subject] + mode + [String(localized: record.status.label)]
        let lines = record.entries.map { indentation + timestamp($0.date) + "  " + singleLine($0.line.label) }
        let text = ([title.filter { !$0.isEmpty }.map(singleLine).joined(separator: "  ")] + lines).joined(separator: "\n")
        return LogRedactor.maskingHome(in: text, layout: layout) + "\n"
    }

    private static func timestamp(_ date: Date) -> String {
        date.formatted(Date.ISO8601FormatStyle(dateTimeSeparator: .space, timeZone: .current).year().month().day().time(includingFractionalSeconds: false))
    }

    private static func singleLine(_ text: String) -> String {
        String(String.UnicodeScalarView(text.unicodeScalars.map { $0.properties.generalCategory == .control ? " " : $0 }))
    }
}
