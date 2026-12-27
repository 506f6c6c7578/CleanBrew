import Foundation
import RegexBuilder

package enum LogRedactor {
    private static let mask = "••••••••"

    package static func maskingSecrets(in text: String) -> String {
        text
            .replacing(#/([A-Za-z_][A-Za-z0-9_\-]*)(["']?\s*[=:]\s*["']?)([^\s"']+)/#) { match in
                let variable = EnvironmentVariable(name: String(match.1), value: String(match.3), origin: nil)
                return match.1 + match.2 + variable.displayedValue
            }
            .replacing(#/:\/\/[^\/\s@]+@/#) { _ in "://\(mask)@" }
            .replacing(#/\b(Bearer|Authorization:\s*Basic)\s+[A-Za-z0-9+\/=._~\-]{8,}/#.ignoresCase()) { "\($0.1) \(mask)" }
            .replacing(#/\b(gh[pousr]_|github_pat_|glpat-|sk-)[A-Za-z0-9_\-]{8,}/#) { _ in mask }
    }

    package static func maskingHome(in text: String, layout: FileSystemLayout = .system) -> String {
        let home = Regex {
            layout.home.path
            NegativeLookahead { #/[\p{L}\p{N}_\-]/# }
        }
        return text.replacing(home.ignoresCase(), with: "~")
    }
}
