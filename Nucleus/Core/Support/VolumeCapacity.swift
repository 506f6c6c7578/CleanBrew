import Foundation

package struct VolumeCapacity: Hashable, Sendable {
    package let total: Int64
    package let available: Int64
    package let purgeable: Int64

    package var free: Int64 { available - purgeable }
    package var availableFraction: Double { total > 0 ? Double(available) / Double(total) : 0 }

    package static func current(of url: URL = .homeDirectory) -> VolumeCapacity? {
        let keys: Set<URLResourceKey> = [
            .volumeTotalCapacityKey, .volumeAvailableCapacityKey, .volumeAvailableCapacityForImportantUsageKey,
        ]
        guard let values = try? url.resourceValues(forKeys: keys),
              let total = values.volumeTotalCapacity,
              let free = values.volumeAvailableCapacity,
              let available = values.volumeAvailableCapacityForImportantUsage
        else { return nil }
        return VolumeCapacity(total: Int64(total), available: available, purgeable: max(0, available - Int64(free)))
    }

    static func writableSpace(at url: URL) -> Int64 {
        var volume = statfs()
        let free = statfs(url.path, &volume) == 0 ? Int64(clamping: volume.f_bavail) * Int64(volume.f_bsize) : 0
        return max(free, current(of: url)?.available ?? 0)
    }

    static func itemCount(onVolumeOf path: String) -> Int64? {
        var volume = statfs()
        guard statfs(path, &volume) == 0, volume.f_files > volume.f_ffree else { return nil }
        return Int64(clamping: volume.f_files - volume.f_ffree)
    }
}
