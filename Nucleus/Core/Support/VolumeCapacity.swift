import Foundation

package struct VolumeCapacity: Hashable, Sendable {
    package let available: Int64
    package let purgeable: Int64

    package static func current(of url: URL = .homeDirectory) -> VolumeCapacity? {
        let keys: Set<URLResourceKey> = [.volumeAvailableCapacityKey, .volumeAvailableCapacityForImportantUsageKey]
        guard let values = try? url.resourceValues(forKeys: keys),
              let free = values.volumeAvailableCapacity,
              let available = values.volumeAvailableCapacityForImportantUsage
        else { return nil }
        return VolumeCapacity(available: available, purgeable: max(0, available - Int64(free)))
    }

    static func itemCount(onVolumeOf path: String) -> Int64? {
        var volume = statfs()
        guard statfs(path, &volume) == 0, volume.f_files > volume.f_ffree else { return nil }
        return Int64(clamping: volume.f_files - volume.f_ffree)
    }
}
