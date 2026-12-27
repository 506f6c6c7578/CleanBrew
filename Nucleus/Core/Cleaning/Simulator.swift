import Foundation

package struct SimulatorRuntime: Identifiable, Hashable, Sendable {
    package let id: String
    package let name: String
    package let size: Int64
    package let lastUsed: Date?
    package let isDeletable: Bool
    package let isDeleting: Bool
    package let deviceCount: Int
    package let isInUse: Bool
}

package struct SimulatorDevice: Identifiable, Hashable, Sendable {
    package let id: String
    package let name: String
    package let runtimeName: String
    package let size: Int64?
    package let lastUsed: Date?
    package let isAvailable: Bool
    package let isShutDown: Bool
}

package struct SimulatorInventory: Sendable {
    package static let empty = SimulatorInventory(runtimes: [], devices: [])

    package let runtimes: [SimulatorRuntime]
    package let devices: [SimulatorDevice]

    package var unavailableDevices: [SimulatorDevice] { devices.filter { !$0.isAvailable && $0.isShutDown } }
}
