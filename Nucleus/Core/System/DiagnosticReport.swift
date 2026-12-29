import Foundation

package struct DiagnosticReport: Sendable {
    private static let maximumOperations = 20
    private static let indentation = "  "

    package let text: String

    package init(
        version: String?, machine: MachineInfo = .current(), hasFullDiskAccess: Bool, review: Review, records: [LogRecord],
        layout: FileSystemLayout = .system
    ) {
        let unknown = String(localized: "inconnue")
        let access = hasFullDiskAccess ? String(localized: "oui") : String(localized: "non")
        let identity: [String] = [
            "Nucleus \(version ?? unknown)",
            "macOS \(machine.systemVersion)",
            [machine.processor, machine.memory.formatted(.byteCount(style: .memory))].joined(separator: ", "),
            String(localized: "Accès complet au disque : \(access)"),
            review.capacity.map {
                String(localized: "Espace disponible : \($0.available.formatted(.byteCount(style: .file))) sur \($0.total.formatted(.byteCount(style: .file)))")
            },
            review.battery.map { String(localized: "Capacité de la batterie : \($0.healthLabel)") },
        ].compactMap { $0 }
        let sections: [(title: String, lines: [String])] = [
            (String(localized: "Protections"), review.protections.map { Self.line($0.level.label, String(localized: $0.kind.title)) }),
            (String(localized: "À examiner"), review.findings.map { Self.line($0.severity.label, $0.title) }),
            (String(localized: "Non vérifié"), review.unverified),
            (String(localized: "Dernières opérations"), records.prefix(Self.maximumOperations).map(Self.line)),
        ]
        let blocks = [identity.joined(separator: "\n")] + sections.map { title, lines in
            ([title] + (lines.isEmpty ? [String(localized: "Aucun élément")] : lines).map { Self.indentation + $0 }).joined(separator: "\n")
        }
        text = LogRedactor.maskingHome(in: blocks.joined(separator: "\n\n"), layout: layout) + "\n"
    }

    private static func line(_ label: LocalizedStringResource, _ title: String) -> String {
        "[\(String(localized: label))] \(title)"
    }

    private static func line(_ record: LogRecord) -> String {
        let mode = record.isSimulation ? [String(localized: "Simulation")] : []
        let details = [record.date.formatted(.iso8601.year().month().day()), String(localized: record.category.title)] + mode
        return line(record.status.label, details.joined(separator: ", "))
    }
}
