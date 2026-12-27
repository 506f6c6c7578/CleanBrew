import Foundation

package struct CrashReport: Identifiable, Hashable, Sendable {
    package enum Cause: Hashable, Sendable {
        case memoryAccess
        case internalError
        case resourceLimit
        case missingLibrary
        case invalidSignature
        case stopped
        case unknown
    }

    package let url: URL
    package let name: String
    package let bundleIdentifier: String?
    package let version: String?
    package let program: String?
    package let date: Date
    package let cause: Cause

    package var id: String { url.path }

    var isFromMacOS: Bool {
        if let program, ["/System/", "/usr/bin/", "/usr/sbin/", "/usr/libexec/", "/bin/", "/sbin/", "/Library/Apple/"].contains(where: program.hasPrefix) {
            return true
        }
        return bundleIdentifier.map { LibraryEntryName($0).isApple } ?? false
    }
}

package struct CrashingProgram: Identifiable, Hashable, Sendable {
    private static let recentPeriod: TimeInterval = 7 * 86400
    private static let frequentCount = 3

    package let id: String
    package let name: String
    package let location: URL?
    package let isFromMacOS: Bool
    package let reports: [CrashReport]

    package var lastDate: Date { reports.first?.date ?? .distantPast }

    package func isFrequent(at date: Date = .now) -> Bool {
        reports.count { date.timeIntervalSince($0.date) <= Self.recentPeriod } >= Self.frequentCount
    }
}

package struct CrashReportService: Sendable {
    private struct Header: Decodable {
        let bug_type: String
        let timestamp: String
        let app_name: String?
        let bundleID: String?
        let app_version: String?
        let is_simulated: Int?
    }

    private struct Body: Decodable {
        struct Exception: Decodable {
            let type: String?
        }

        struct Termination: Decodable {
            let namespace: String?
        }

        let procPath: String?
        let exception: Exception?
        let termination: Termination?
    }

    private static let crashType = "309"
    private static let fileExtension = "ips"
    private static let maximumFileSize: Int64 = 50_000_000

    private let folders: [URL]
    private let runtime: any ApplicationRuntime

    package init(layout: FileSystemLayout = .system, runtime: any ApplicationRuntime = SystemApplicationRuntime()) {
        folders = [layout.userLibrary, layout.sharedLibrary].flatMap { library in
            ["Logs/DiagnosticReports", "Logs/DiagnosticReports/Retired"].map { library.appending(path: $0) }
        }
        self.runtime = runtime
    }

    package func programs(progress: WorkProgress? = nil) async -> [CrashingProgram] {
        let files = folders.flatMap(FileInspector.children).filter { $0.pathExtension == Self.fileExtension }
        let reports = await files.concurrentCompactMap(progress: progress) { url in
            guard let status = FileInspector.fileStatus(of: url.path), status.kind == .regularFile, status.size <= Self.maximumFileSize,
                  let data = try? Data(contentsOf: url)
            else { return CrashReport?.none }
            return Self.report(at: url, data)
        }
        return Dictionary(grouping: reports) { $0.bundleIdentifier ?? $0.name }.map(program).sorted { ($0.lastDate, $1.id) > ($1.lastDate, $0.id) }
    }

    static func report(at url: URL, _ data: Data) -> CrashReport? {
        guard let separator = data.firstIndex(of: UInt8(ascii: "\n")),
              let header = try? JSONDecoder().decode(Header.self, from: data[..<separator]),
              header.bug_type == crashType, header.is_simulated != 1,
              let name = header.app_name, !name.isEmpty, let date = date(from: header.timestamp)
        else { return nil }
        let body = try? JSONDecoder().decode(Body.self, from: data[data.index(after: separator)...])
        return CrashReport(
            url: url,
            name: name,
            bundleIdentifier: header.bundleID.flatMap { $0.isEmpty ? nil : $0 },
            version: header.app_version.flatMap { $0.isEmpty ? nil : $0 },
            program: body?.procPath,
            date: date,
            cause: cause(exception: body?.exception?.type, namespace: body?.termination?.namespace)
        )
    }

    private static func cause(exception: String?, namespace: String?) -> CrashReport.Cause {
        switch (namespace, exception) {
        case ("DYLD", _): .missingLibrary
        case ("CODESIGNING", _): .invalidSignature
        case (_, "EXC_BAD_ACCESS"): .memoryAccess
        case (_, "EXC_RESOURCE"): .resourceLimit
        case (_, "EXC_BREAKPOINT"), (_, "EXC_BAD_INSTRUCTION"), (_, "EXC_ARITHMETIC"), (_, "EXC_GUARD"): .internalError
        case (_, "EXC_CRASH"): .stopped
        default: .unknown
        }
    }

    private static func date(from text: String) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss.SS Z"
        return formatter.date(from: text)
    }

    private func program(_ id: String, _ reports: [CrashReport]) -> CrashingProgram {
        let reports = reports.sorted { $0.date > $1.date }
        let latest = reports.first
        return CrashingProgram(
            id: id,
            name: latest?.name ?? id,
            location: latest.flatMap(location),
            isFromMacOS: latest?.isFromMacOS ?? false,
            reports: reports
        )
    }

    private func location(of report: CrashReport) -> URL? {
        if let installed = report.bundleIdentifier.flatMap({ runtime.installedLocations(ofIdentifier: $0).first }) { return installed }
        return report.program
            .flatMap { FileInspector.enclosingApplication(of: URL(filePath: $0)) }
            .flatMap { FileInspector.exists($0.path) ? $0 : nil }
    }
}
