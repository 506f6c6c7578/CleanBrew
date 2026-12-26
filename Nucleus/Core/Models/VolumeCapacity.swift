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
}
