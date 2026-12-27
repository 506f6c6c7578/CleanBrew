import Foundation

package enum BrewfileError: DescribedError, Equatable, Sendable {
    case tooLarge
    case unsupportedLine(Int)
    case empty

    package var message: LocalizedStringResource {
        switch self {
        case .tooLarge: "Ce fichier est trop volumineux pour être un Brewfile"
        case let .unsupportedLine(number):
            "La ligne \(number) contient une instruction que Nucleus ne sait pas vérifier. Rien n'a été installé."
        case .empty: "Ce Brewfile ne contient aucun paquet"
        }
    }
}

package struct Brewfile: Hashable, Sendable {
    package enum Kind: String, CaseIterable, Sendable {
        case tap
        case brew
        case cask
        case mas
        case vscode

        package var title: LocalizedStringResource {
            switch self {
            case .tap: "Dépôts tiers"
            case .brew: "Outils"
            case .cask: "Applications"
            case .mas: "App Store"
            case .vscode: "Extensions Visual Studio Code"
            }
        }
    }

    package struct Entry: Identifiable, Hashable, Sendable {
        package let kind: Kind
        package let name: String
        package let source: String

        package var id: String { source }
    }

    package static let maximumSize = 1_000_000

    package let entries: [Entry]

    package var contents: String { entries.map(\.source).joined(separator: "\n") + "\n" }

    package init(_ data: Data) throws(BrewfileError) {
        guard data.count <= Self.maximumSize else { throw .tooLarge }
        var entries: [Entry] = []
        let lines = String(decoding: data, as: UTF8.self).split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
        for (index, line) in lines.enumerated() {
            let line = line.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty, !line.hasPrefix("#") else { continue }
            guard let entry = Self.entry(line) else { throw .unsupportedLine(index + 1) }
            if !entries.contains(entry) { entries.append(entry) }
        }
        guard !entries.isEmpty else { throw .empty }
        self.entries = entries
    }

    private static func entry(_ line: String) -> Entry? {
        let pattern = #/(?<kind>[a-z]+) (?<name>"[A-Za-z0-9][^"\\#]*"|'[A-Za-z0-9][^'\\]*')(?<options>(?:, .+)?)/#
        guard let match = line.wholeMatch(of: pattern), let kind = Kind(rawValue: String(match.kind)),
              isSupported(options: match.options)
        else { return nil }
        return Entry(kind: kind, name: String(match.name.dropFirst().dropLast()), source: line)
    }

    private static func isSupported(options: Substring) -> Bool {
        let option = #/, (?:"https:\/\/[^"\\#\s]+"|(?:link|restart_service|start_service|id|greedy|trusted): (?:true|false|[0-9]+|:[a-z_]+)|args: \[(?:"[a-zA-Z0-9][a-zA-Z0-9=._\-]*"(?:, )?)*\])/#
        var remainder = options
        while let match = remainder.prefixMatch(of: option) { remainder = remainder[match.range.upperBound...] }
        return remainder.isEmpty
    }
}
