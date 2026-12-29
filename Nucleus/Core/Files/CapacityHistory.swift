import Foundation

package struct CapacitySample: DailySample, Hashable, Identifiable {
    package let date: Date
    package let available: Int64
    package let total: Int64

    package var id: Date { date }
}

package typealias CapacityHistory = DailyHistory<CapacitySample>

extension DailyHistory<CapacitySample> {
    package static var retentionDays: Int { 365 }

    package init(layout: FileSystemLayout = .system) {
        self.init(fileURL: layout.dataFolder.appending(path: "capacity.json"), maximumSamples: Self.retentionDays)
    }

    package func record(_ capacity: VolumeCapacity, at date: Date = .now, calendar: Calendar = .current) throws {
        try record(CapacitySample(date: date, available: capacity.available, total: capacity.total), calendar: calendar)
    }
}
