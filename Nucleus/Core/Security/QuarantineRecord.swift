import Foundation

package struct QuarantineRecord: Hashable, Sendable {
    private static let attribute = "com.apple.quarantine"
    private static let userApprovedFlag = 0x40
    private static let maximumLength = 4096

    package let isApproved: Bool
    package let date: Date?
    package let agent: String?

    package init?(url: URL) {
        guard let value = Self.value(of: url) else { return nil }
        self.init(String(decoding: value, as: UTF8.self))
    }

    static func value(of url: URL) -> [UInt8]? {
        var buffer = [UInt8](repeating: 0, count: maximumLength)
        let length = getxattr(url.path, attribute, &buffer, buffer.count, 0, XATTR_NOFOLLOW)
        return length > 0 ? Array(buffer.prefix(length)) : nil
    }

    static func write(_ value: [UInt8], to path: String) -> Bool {
        setxattr(path, attribute, value, value.count, 0, XATTR_NOFOLLOW) == 0
    }

    init?(_ value: String) {
        let fields = value.split(separator: ";", omittingEmptySubsequences: false)
        guard fields.count >= 3, let flags = Int(fields[0], radix: 16) else { return nil }
        isApproved = flags & Self.userApprovedFlag != 0
        date = Int(fields[1], radix: 16).map { Date(timeIntervalSince1970: TimeInterval($0)) }
        agent = fields[2].isEmpty ? nil : String(fields[2]).replacing(#"\x20"#, with: " ")
    }
}
