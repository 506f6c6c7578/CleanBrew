import Foundation
import IOKit

package struct BatteryStatus: Hashable, Sendable {
    package let charge: Int
    package let cycleCount: Int
    package let ratedCycleCount: Int?
    package let designCapacity: Int
    package let maximumCapacity: Int
    package let temperature: Double?
    package let power: Double
    package let adapterPower: Int?
    package let isCharging: Bool
    package let isPluggedIn: Bool

    package var health: Double { min(1, Double(maximumCapacity) / Double(designCapacity)) }

    init?(properties: [String: Any], pack: [String: Any] = [:]) {
        let details = [pack, properties].compactMap { $0["BatteryData"] as? [String: Any] }.reduce(into: [:]) { $0.merge($1) { $1 } }
        func number(_ key: String) -> NSNumber? { (properties[key] ?? details[key]) as? NSNumber }

        guard let design = number("DesignCapacity")?.intValue, design > 0,
              let maximum = (number("AppleRawMaxCapacity") ?? number("NominalChargeCapacity"))?.intValue,
              let charge = (properties["CurrentCapacity"] as? NSNumber)?.intValue,
              let cycles = number("CycleCount")?.intValue
        else { return nil }
        let amperage = number("InstantAmperage") ?? number("Amperage")
        self.charge = charge
        cycleCount = cycles
        ratedCycleCount = number("DesignCycleCount9C")?.intValue
        designCapacity = design
        maximumCapacity = maximum
        temperature = number("Temperature").map { $0.doubleValue / 100 }
        power = Double(amperage?.int64Value ?? 0) * (number("Voltage")?.doubleValue ?? 0) / 1_000_000
        isPluggedIn = number("ExternalConnected")?.boolValue ?? false
        adapterPower = isPluggedIn ? ((properties["AdapterDetails"] as? [String: Any])?["Watts"] as? NSNumber)?.intValue : nil
        isCharging = number("IsCharging")?.boolValue ?? false
    }

    package static func current() -> BatteryStatus? {
        properties(ofService: "AppleSmartBattery").flatMap {
            BatteryStatus(properties: $0, pack: properties(ofService: "AppleSmartBatteryPack") ?? [:])
        }
    }

    private static func properties(ofService name: String) -> [String: Any]? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching(name))
        guard service != IO_OBJECT_NULL else { return nil }
        defer { IOObjectRelease(service) }
        var properties: Unmanaged<CFMutableDictionary>?
        guard IORegistryEntryCreateCFProperties(service, &properties, kCFAllocatorDefault, 0) == KERN_SUCCESS else { return nil }
        return properties?.takeRetainedValue() as? [String: Any]
    }
}

package struct BatterySample: DailySample, Hashable, Identifiable {
    package let date: Date
    package let health: Double
    package let cycleCount: Int

    package var id: Date { date }
}

package typealias BatteryHistory = DailyHistory<BatterySample>

extension DailyHistory<BatterySample> {
    private static var maximumSamples: Int { 1500 }

    package init(layout: FileSystemLayout = .system) {
        self.init(fileURL: layout.dataFolder.appending(path: "battery.json"), maximumSamples: Self.maximumSamples)
    }

    package func record(_ status: BatteryStatus, at date: Date = .now, calendar: Calendar = .current) throws {
        try record(BatterySample(date: date, health: status.health, cycleCount: status.cycleCount), calendar: calendar)
    }
}
