import Foundation

package struct HostsFile: Hashable, Sendable {
    package struct Entry: Identifiable, Hashable, Sendable {
        package let id: Int
        package let address: String
        package let names: [String]
        package let isEnabled: Bool
        package let profile: String?

        package var isProtected: Bool { names.contains(where: HostsFile.protectedNames.contains) }
    }

    package struct Profile: Identifiable, Hashable, Sendable {
        package let name: String
        package let entries: [Entry]

        package var id: String { name }
        package var isEnabled: Bool { entries.contains(where: \.isEnabled) }
    }

    package struct Additions: Hashable, Sendable {
        package let lines: [String]
        package let rejected: [String]
    }

    private static let protectedNames: Set<String> = ["localhost", "broadcasthost"]
    private static let profileStart = "# >>> nucleus: "
    private static let profileEnd = "# <<< nucleus: "
    private static let maximumProfileNameLength = 40
    private static let maximumHostLength = 253

    private var lines: [String] { didSet { entries = Self.entries(in: lines) } }
    package private(set) var entries: [Entry]

    package init(text: String) {
        lines = text.components(separatedBy: "\n")
        entries = Self.entries(in: lines)
    }

    package var text: String { lines.joined(separator: "\n") }

    package static func == (first: HostsFile, second: HostsFile) -> Bool { first.lines == second.lines }

    package func hash(into hasher: inout Hasher) { hasher.combine(lines) }

    private static func entries(in lines: [String]) -> [Entry] {
        var profile: String?
        return lines.enumerated().compactMap { index, line in
            if let name = Self.name(in: line, after: Self.profileStart) {
                profile = name
            } else if Self.name(in: line, after: Self.profileEnd) != nil {
                profile = nil
            } else {
                return Self.entry(in: line, id: index, profile: profile)
            }
            return nil
        }
    }

    package var profiles: [Profile] {
        let entries = Dictionary(grouping: entries.filter { $0.profile != nil }) { $0.profile ?? "" }
        return lines.compactMap { Self.name(in: $0, after: Self.profileStart) }
            .reduce(into: [String]()) { names, name in if !names.contains(name) { names.append(name) } }
            .map { Profile(name: $0, entries: entries[$0] ?? []) }
    }

    package static func isValid(profileName name: String) -> Bool {
        name.count <= maximumProfileNameLength && name == name.trimmingCharacters(in: .whitespacesAndNewlines)
            && !name.isEmpty && name.rangeOfCharacter(from: .newlines.union(.controlCharacters)) == nil
    }

    package static func additions(from text: String) -> Additions {
        let candidates = text.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.hasPrefix("#") }
        let accepted = candidates.filter { entry(in: $0, id: 0, profile: nil).map { !$0.isProtected } ?? false }
        let known = Set(accepted)
        return Additions(lines: accepted, rejected: candidates.filter { !known.contains($0) })
    }

    package mutating func setEnabled(_ isEnabled: Bool, _ targets: [Entry]) {
        let current = Set(entries)
        var updated = lines
        for entry in targets where !entry.isProtected && entry.isEnabled != isEnabled && current.contains(entry) {
            let line = updated[entry.id]
            updated[entry.id] = isEnabled ? String(line.drop { $0 == "#" || $0.isWhitespace }) : "# " + line
        }
        lines = updated
    }

    package mutating func remove(_ targets: [Entry]) {
        let removed = Set(targets.filter { !$0.isProtected }).intersection(entries).map(\.id)
        lines = lines.enumerated().filter { !removed.contains($0.offset) }.map(\.element)
    }

    package mutating func removeProfile(_ name: String) {
        remove(profiles.first { $0.name == name }?.entries ?? [])
        lines.removeAll { Self.isMarker($0, of: name) }
    }

    package mutating func add(_ additions: Additions, profile: String?) {
        guard let profile else {
            appendAtEnd(additions.lines)
            return
        }
        if let end = lines.firstIndex(where: { Self.name(in: $0, after: Self.profileEnd) == profile }) {
            lines.insert(contentsOf: additions.lines, at: end)
        } else {
            appendAtEnd([Self.profileStart + profile] + additions.lines + [Self.profileEnd + profile])
        }
    }

    private mutating func appendAtEnd(_ added: [String]) {
        let content = lines.reversed().drop(while: \.isEmpty).reversed()
        lines = content + added + [""]
    }

    private static func isMarker(_ line: String, of name: String) -> Bool {
        [profileStart, profileEnd].contains { Self.name(in: line, after: $0) == name }
    }

    private static func name(in line: String, after marker: String) -> String? {
        guard line.hasPrefix(marker) else { return nil }
        return line.dropFirst(marker.count).trimmingCharacters(in: .whitespaces)
    }

    private static func entry(in line: String, id: Int, profile: String?) -> Entry? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        let isEnabled = !trimmed.hasPrefix("#")
        let content = (isEnabled ? trimmed[...] : trimmed.drop { $0 == "#" }).prefix { $0 != "#" }
        let columns = content.split(whereSeparator: \.isWhitespace).map(String.init)
        guard let address = columns.first, isAddress(address) else { return nil }
        let names = Array(columns.dropFirst())
        guard !names.isEmpty, names.allSatisfy(isHostName) else { return nil }
        return Entry(id: id, address: address, names: names, isEnabled: isEnabled, profile: profile)
    }

    private static func isAddress(_ text: String) -> Bool {
        var storage = in6_addr()
        let address = String(text.prefix { $0 != "%" })
        return inet_pton(AF_INET, text, &storage) == 1 || inet_pton(AF_INET6, address, &storage) == 1
    }

    private static func isHostName(_ text: String) -> Bool {
        let name = text.utf8.last == UInt8(ascii: ".") ? text.utf8.dropLast() : text.utf8[...]
        let hyphen = UInt8(ascii: "-")
        return name.count <= maximumHostLength && name.split(separator: UInt8(ascii: "."), omittingEmptySubsequences: false).allSatisfy { label in
            !label.isEmpty && label.first != hyphen && label.last != hyphen && label.allSatisfy { byte in
                let character = Character(UnicodeScalar(byte))
                return character.isASCII && (character.isLetter || character.isNumber) || byte == UInt8(ascii: "_") || byte == hyphen
            }
        }
    }
}
