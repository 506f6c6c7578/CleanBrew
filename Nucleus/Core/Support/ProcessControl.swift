import Foundation

package protocol ProcessControlling: Sendable {
    func process(_ pid: pid_t) -> RunningProcess?
    func send(_ signal: Int32, to pid: pid_t) throws
}

package struct SystemProcessControl: ProcessControlling {
    private static let maximumPathLength = 4 * Int(MAXPATHLEN)

    package init() {}

    package func process(_ pid: pid_t) -> RunningProcess? {
        var information = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var request = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        guard sysctl(&request, UInt32(request.count), &information, &size, nil, 0) == 0, size > 0,
              information.kp_proc.p_pid == pid, Int32(information.kp_proc.p_stat) != SZOMB
        else { return nil }
        let start = information.kp_proc.p_un.__p_starttime
        return RunningProcess(
            pid: pid,
            userID: information.kp_eproc.e_ucred.cr_uid,
            startDate: Date(timeIntervalSince1970: TimeInterval(start.tv_sec) + TimeInterval(start.tv_usec) / 1_000_000),
            commandName: withUnsafeBytes(of: information.kp_proc.p_comm) { Self.text($0) },
            executable: Self.executable(of: pid)
        )
    }

    package func send(_ signal: Int32, to pid: pid_t) throws {
        guard kill(pid, signal) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EPERM) }
    }

    static func identifiers() -> [pid_t] {
        var pids = [pid_t](repeating: 0, count: Int(proc_listallpids(nil, 0)) + 64)
        let count = Int(proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.stride)))
        return Array(pids.prefix(max(0, count)))
    }

    @Sendable static func runningExecutables() -> [String] {
        identifiers().compactMap { executable(of: $0)?.path }
    }

    private static func executable(of pid: pid_t) -> URL? {
        var path = [UInt8](repeating: 0, count: maximumPathLength)
        guard proc_pidpath(pid, &path, UInt32(path.count)) > 0 else { return nil }
        return URL(filePath: path.withUnsafeBytes(text))
    }

    private static func text(_ bytes: UnsafeRawBufferPointer) -> String {
        String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
    }
}
