import Foundation

enum Terminal {
    static var isInteractive: Bool { isatty(STDIN_FILENO) == 1 }

    static func printColumns(_ values: String...) {
        print(values.joined(separator: "\t"))
    }

    static func printError(_ message: String) {
        FileHandle.standardError.write(Data((String(localized: "Erreur : \(message)") + "\n").utf8))
    }

    static func confirm(_ question: String) -> Bool {
        print(question + " " + String(localized: "[o/N]") + " ", terminator: "")
        fflush(stdout)
        return ["o", "oui", "y", "yes"].contains(readLine()?.trimmingCharacters(in: .whitespaces).lowercased() ?? "")
    }

    static func size(_ bytes: Int64) -> String {
        bytes.formatted(.byteCount(style: .file))
    }
}
