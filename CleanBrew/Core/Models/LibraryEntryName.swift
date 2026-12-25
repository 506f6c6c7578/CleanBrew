import Foundation

package struct LibraryEntryName: Hashable, Sendable {
    package let fileName: String
    package let stem: String
    package let teamIdentifier: String?
    package let identifier: ReverseDomainIdentifier?

    private static let knownSuffixes = [".plist", ".savedState", ".binarycookies"]
    private static let groupPrefixes = ["group.", "groups."]

    package init(_ fileName: String) {
        self.fileName = fileName
        let withoutSuffix = Self.removingKnownSuffix(from: fileName)
        stem = Self.removingHostIdentifier(from: withoutSuffix)

        var remainder = Substring(stem)
        var team: String?
        while true {
            if let prefix = Self.groupPrefixes.first(where: { remainder.hasPrefix($0) }) {
                remainder = remainder.dropFirst(prefix.count)
            } else if team == nil, let candidate = Self.teamPrefix(of: remainder) {
                team = candidate
                remainder = remainder.dropFirst(candidate.count + 1)
            } else {
                break
            }
        }
        teamIdentifier = team
        identifier = ReverseDomainIdentifier(String(remainder))
    }

    package var isApple: Bool {
        identifier?.isApple ?? false
    }

    private static func removingKnownSuffix(from name: String) -> String {
        guard let suffix = knownSuffixes.first(where: { name.lowercased().hasSuffix($0.lowercased()) }),
              name.count > suffix.count
        else { return name }
        return String(name.dropLast(suffix.count))
    }

    private static func removingHostIdentifier(from name: String) -> String {
        guard let separator = name.lastIndex(of: "."),
              UUID(uuidString: String(name[name.index(after: separator)...])) != nil
        else { return name }
        return String(name[..<separator])
    }

    private static func teamPrefix(of name: Substring) -> String? {
        guard let separator = name.firstIndex(of: ".") else { return nil }
        let candidate = name[..<separator]
        guard candidate.count == 10,
              candidate.allSatisfy({ $0.isASCII && ($0.isUppercase || $0.isNumber) })
        else { return nil }
        return String(candidate)
    }
}
