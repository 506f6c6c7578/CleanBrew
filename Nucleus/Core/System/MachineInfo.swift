import Foundation

package struct MachineInfo: Hashable, Sendable {
    package let processor: String
    package let memory: Int64
    package let systemVersion: String

    package static func current() -> MachineInfo {
        let version = ProcessInfo.processInfo.operatingSystemVersion
        let numbers = [version.majorVersion, version.minorVersion] + (version.patchVersion > 0 ? [version.patchVersion] : [])
        return MachineInfo(
            processor: value(of: "machdep.cpu.brand_string") ?? "Apple Silicon",
            memory: Int64(clamping: ProcessInfo.processInfo.physicalMemory),
            systemVersion: numbers.map(String.init).joined(separator: ".")
        )
    }

    private static func value(of name: String) -> String? {
        var length = 0
        guard sysctlbyname(name, nil, &length, nil, 0) == 0, length > 0 else { return nil }
        var bytes = [UInt8](repeating: 0, count: length)
        guard sysctlbyname(name, &bytes, &length, nil, 0) == 0 else { return nil }
        return String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
    }
}
