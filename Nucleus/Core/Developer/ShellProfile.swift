import Foundation

package struct PathRemoval: Hashable, Sendable {
    package let file: URL
    package let line: Int
    package let text: String
}

struct ShellProfile {
    private static let names: Set<String> = [".zprofile", ".zshrc", ".zlogin", ".bash_profile", ".bash_login", ".profile"]
    private static let blockStarts: Set<Substring> = ["if", "case", "do", "{", "("]
    private static let blockEnds: Set<Substring> = ["fi", "esac", "done", "}", ")"]

    private let lines: [String]

    init(text: String) {
        lines = text.components(separatedBy: "\n")
    }

    static func isEditable(_ url: URL, in layout: FileSystemLayout) -> Bool {
        names.contains(url.lastPathComponent) && url.deletingLastPathComponent().path == layout.home.path
            && FileInspector.kind(of: url.path) == .regularFile && FileInspector.canonicalPath(url.path) == url.path
            && FileManager.default.isWritableFile(atPath: url.path)
    }

    static func adds(onlyOneOf spellings: [String], _ line: String) -> Bool {
        let assignment = line.hasPrefix("export ") ? String(line.dropFirst("export ".count)) : line
        return spellings.contains { directory in
            ["$PATH", "${PATH}"].contains { path in
                ["\(path):\(directory)", "\(directory):\(path)"].contains { assignment == "PATH=\"\($0)\"" || assignment == "PATH=\($0)" }
            }
        }
    }

    func removing(_ removal: PathRemoval) -> String? {
        let index = removal.line - 1
        guard lines.indices.contains(index), lines[index] == removal.text, isStandalone(index) else { return nil }
        var remaining = lines
        remaining.remove(at: index)
        return remaining.joined(separator: "\n")
    }

    private func isStandalone(_ index: Int) -> Bool {
        let previous = lines[..<index]
        guard previous.last?.hasSuffix("\\") != true, !previous.contains(where: Self.startsHereDocument) else { return false }
        return previous.reduce(0) { $0 + Self.depthChange(in: $1) } == 0
    }

    private static func startsHereDocument(_ line: String) -> Bool {
        line.replacing("<<<", with: "").contains("<<")
    }

    private static func depthChange(in line: String) -> Int {
        guard !line.trimmingCharacters(in: .whitespaces).hasPrefix("#") else { return 0 }
        return line.split { $0.isWhitespace || $0 == ";" }.reduce(0) { depth, word in
            depth + (blockStarts.contains(word) || word.hasSuffix("(){") || word.hasSuffix("=(") ? 1 : 0) - (blockEnds.contains(word) ? 1 : 0)
        }
    }
}
