import Foundation

struct ReleaseNotes: Identifiable, Equatable {
    struct Line: Equatable {
        enum Style {
            case heading
            case item
            case paragraph
        }

        let style: Style
        let text: AttributedString

        init(markdown: String) {
            let content: Substring
            if let heading = markdown.firstMatch(of: /^#+\s+(.+)/) {
                (style, content) = (.heading, heading.1)
            } else if let item = markdown.firstMatch(of: /^[-*]\s+(.+)/) {
                (style, content) = (.item, item.1)
            } else {
                (style, content) = (.paragraph, markdown[...])
            }
            text = (try? AttributedString(markdown: String(content))) ?? AttributedString(content)
        }
    }

    let version: String
    let lines: [Line]

    var id: String { version }

    init(version: String, markdown: String) {
        self.version = version
        lines = markdown.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .map(Line.init)
    }

    static let history: [ReleaseNotes] = (Bundle.main.urls(forResourcesWithExtension: "md", subdirectory: "ReleaseNotes") ?? [])
        .compactMap { url in
            guard let markdown = try? String(contentsOf: url, encoding: .utf8) else { return nil }
            return ReleaseNotes(version: url.deletingPathExtension().lastPathComponent, markdown: markdown)
        }
        .sorted { $0.version.compare($1.version, options: .numeric) == .orderedDescending }
}
