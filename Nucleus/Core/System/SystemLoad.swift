import Foundation

private let host = mach_host_self()

package struct ProcessorTime: Hashable, Sendable {
    let busy: [UInt32]
    let idle: UInt32

    package static func current() -> ProcessorTime? {
        var information = host_cpu_load_info()
        let status = readHostStatistics(into: &information) { host_statistics(host, HOST_CPU_LOAD_INFO, $0, $1) }
        guard status == KERN_SUCCESS else { return nil }
        let ticks = information.cpu_ticks
        return ProcessorTime(busy: [ticks.0, ticks.1, ticks.3], idle: ticks.2)
    }

    package func usage(since earlier: ProcessorTime) -> Double? {
        let busy = zip(busy, earlier.busy).reduce(0) { $0 + UInt64($1.0 &- $1.1) }
        let total = busy + UInt64(idle &- earlier.idle)
        return total > 0 ? Double(busy) / Double(total) : nil
    }
}

package struct MemoryUsage: Hashable, Sendable {
    package let used: Int64
    package let total: Int64

    package var fraction: Double { total > 0 ? Double(used) / Double(total) : 0 }

    package static func current() -> MemoryUsage? {
        var statistics = vm_statistics64()
        let status = readHostStatistics(into: &statistics) { host_statistics64(host, HOST_VM_INFO64, $0, $1) }
        guard status == KERN_SUCCESS else { return nil }
        let application = Int64(statistics.internal_page_count) - Int64(statistics.purgeable_count)
        let pages = max(0, application) + Int64(statistics.wire_count) + Int64(statistics.compressor_page_count)
        let total = Int64(clamping: ProcessInfo.processInfo.physicalMemory)
        return MemoryUsage(used: min(total, pages * Int64(getpagesize())), total: total)
    }
}

private func readHostStatistics<Information>(
    into information: inout Information, _ read: (host_info_t, UnsafeMutablePointer<mach_msg_type_number_t>) -> kern_return_t
) -> kern_return_t {
    let capacity = MemoryLayout<Information>.size / MemoryLayout<integer_t>.size
    var count = mach_msg_type_number_t(capacity)
    return withUnsafeMutablePointer(to: &information) { pointer in
        pointer.withMemoryRebound(to: integer_t.self, capacity: capacity) { read($0, &count) }
    }
}
