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

package struct BatterySample: Codable, Hashable, Identifiable, Sendable {
    package let date: Date
    package let health: Double
    package let cycleCount: Int

    package var id: Date { date }
}

package actor BatteryHistory {
    private static let maximumSamples = 1500

    private var store: EntryStore<BatterySample>

    package init(fileURL: URL = BatteryHistory.defaultURL()) {
        store = EntryStore(fileURL: fileURL, maximumEntries: Self.maximumSamples)
    }

    package static func defaultURL(layout: FileSystemLayout = .system) -> URL {
        layout.dataFolder.appending(path: "battery.json")
    }

    package func samples() -> [BatterySample] {
        store.entries().reversed()
    }

    package func record(_ status: BatteryStatus, at date: Date = .now, calendar: Calendar = .current) throws {
        if let latest = store.entries().first, calendar.isDate(latest.date, inSameDayAs: date) { return }
        try store.insert(BatterySample(date: date, health: status.health, cycleCount: status.cycleCount))
    }
}
