import Foundation

package struct ReverseDomainIdentifier: Hashable, Sendable {
    package let rawValue: String
    package let components: [String]

    private static let hostingDomains: Set<String> = ["com.github", "io.github", "com.gitlab", "io.gitlab", "org.sourceforge"]
    private static let genericDomains: Set<String> = [
        "com", "org", "net", "edu", "gov", "info", "app", "dev", "xyz", "llc", "tech", "software", "cloud",
        "studio", "design", "tools", "team", "site", "online", "pro", "biz", "name", "mobi",
    ]
    private static let technicalSuffixes: Set<String> = [
        "shipit", "helper", "renderer", "plugin", "gpu", "launcher", "agent", "xpcservice", "widget", "widgets",
        "quicklook", "thumbnail",
    ]

    package init?(_ rawValue: String) {
        let components = rawValue.lowercased().split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        guard components.count >= 2,
              components.allSatisfy({ !$0.isEmpty && $0.allSatisfy(Self.isAllowed) }),
              components[0].allSatisfy({ $0.isLetter })
        else { return nil }
        self.rawValue = rawValue
        self.components = components
    }

    package static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.components == rhs.components
    }

    package func hash(into hasher: inout Hasher) {
        hasher.combine(components)
    }

    package var isApple: Bool {
        components.starts(with: ["com", "apple"])
    }

    package var hasConventionalDomain: Bool {
        components.count >= 3 && (components[0].count == 2 || Self.genericDomains.contains(components[0]))
    }

    package var vendorComponents: [String]? {
        let length = Self.hostingDomains.contains(components.prefix(2).joined(separator: ".")) ? 3 : 2
        return components.count > length ? Array(components.prefix(length)) : nil
    }

    package func isDescendant(of other: Self) -> Bool {
        components.count > other.components.count && components.starts(with: other.components)
    }

    package func isRelated(to other: Self) -> Bool {
        self == other || isDescendant(of: other) || other.isDescendant(of: self)
    }

    package func isTechnicalDescendant(of other: Self) -> Bool {
        isDescendant(of: other)
            && components.dropFirst(other.components.count).allSatisfy(Self.technicalSuffixes.contains)
    }

    package func sharesVendor(with other: Self) -> Bool {
        guard let vendor = vendorComponents else { return false }
        return vendor == other.vendorComponents
    }

    private static func isAllowed(_ character: Character) -> Bool {
        character.isASCII && (character.isLetter || character.isNumber || character == "-" || character == "_")
    }
}
