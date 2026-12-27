import Foundation

package enum LoginSession {
    private static let startupPeriod: TimeInterval = 120
    private static let consoleLine = "console"

    package static func hasJustStarted(at date: Date = .now) -> Bool {
        startDate().map { date.timeIntervalSince($0) < startupPeriod } ?? false
    }

    static func startDate() -> Date? {
        setutxent()
        defer { endutxent() }
        while let entry = getutxent() {
            let record = entry.pointee
            let line = withUnsafeBytes(of: record.ut_line) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
            let user = withUnsafeBytes(of: record.ut_user) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
            if Int32(record.ut_type) == USER_PROCESS, line == consoleLine, user == NSUserName() {
                return Date(timeIntervalSince1970: TimeInterval(record.ut_tv.tv_sec))
            }
        }
        return nil
    }
}
