import Foundation

package enum SimulatorError: DescribedError, Sendable {
    case unavailable
    case changed
    case inUse
    case commandFailed(String)

    package var message: LocalizedStringResource {
        switch self {
        case .unavailable: "Xcode n'a pas fourni la liste des simulateurs"
        case .changed: "Cet élément a changé depuis l'analyse. Rien n'a été supprimé."
        case .inUse: "Un simulateur est ouvert. Fermez-le, puis réessayez."
        case let .commandFailed(message) where message.isEmpty: "Xcode a refusé la suppression"
        case let .commandFailed(message): "Xcode a refusé la suppression : \(message)"
        }
    }
}

package struct SimulatorService: Sendable {
    private struct RuntimeRecord: Decodable {
        let identifier: String
        let runtimeIdentifier: String?
        let version: String?
        let state: String?
        let deletable: Bool?
        let sizeBytes: Int64?
        let lastUsedAt: String?
    }

    private struct DeviceList: Decodable {
        struct Device: Decodable {
            let udid: String
            let name: String
            let state: String
            let isAvailable: Bool?
            let dataPathSize: Int64?
            let lastBootedAt: String?
            let lastUsedAt: String?
        }

        let devices: [String: [Device]]
    }

    private static let developerDirectories = ["/var/db/xcode_select_link", "/Applications/Xcode.app/Contents/Developer"]
    private static let shutDownState = "Shutdown"

    private let developerDirectory: URL
    private let runner: any CommandRunning

    package init?(runner: any CommandRunning = ProcessRunner()) {
        guard let directory = Self.developerDirectories.first(where: {
            FileManager.default.isExecutableFile(atPath: $0 + "/usr/bin/simctl")
        }) else { return nil }
        self.init(developerDirectory: URL(filePath: directory).resolvingSymlinksInPath(), runner: runner)
    }

    init(developerDirectory: URL, runner: any CommandRunning) {
        self.developerDirectory = developerDirectory
        self.runner = runner
    }

    package func inventory() async throws -> SimulatorInventory {
        async let runtimeOutput = run(["runtime", "list", "-j"])
        async let deviceOutput = run(["list", "devices", "-j"])
        let (runtimes, devices) = try await (runtimeOutput, deviceOutput)
        guard runtimes.status == 0, devices.status == 0 else { throw SimulatorError.unavailable }
        return try Self.parse(runtimes: runtimes.output, devices: devices.output)
    }

    package func delete(_ runtime: SimulatorRuntime) async throws {
        guard let current = try await inventory().runtimes.first(where: { $0.id == runtime.id }), current.isDeletable, !current.isDeleting
        else { throw SimulatorError.changed }
        guard !current.isInUse else { throw SimulatorError.inUse }
        try await delete(["runtime", "delete", runtime.id])
    }

    package func delete(_ devices: [SimulatorDevice]) async throws {
        let identifiers = Set(devices.map(\.id))
        let current = try await inventory().devices.filter { identifiers.contains($0.id) }
        guard current.count == identifiers.count, !current.isEmpty else { throw SimulatorError.changed }
        guard current.allSatisfy(\.isShutDown) else { throw SimulatorError.inUse }
        try await delete(["delete"] + current.map(\.id))
    }

    static func parse(runtimes: Data, devices: Data) throws -> SimulatorInventory {
        let decoder = JSONDecoder()
        guard let records = try? decoder.decode([String: RuntimeRecord].self, from: runtimes),
              let list = try? decoder.decode(DeviceList.self, from: devices)
        else { throw SimulatorError.unavailable }
        let names = Dictionary(records.values.compactMap { record in
            record.runtimeIdentifier.map { ($0, name(ofRuntime: $0, version: record.version)) }
        }) { first, _ in first }
        return SimulatorInventory(
            runtimes: records.values.filter { isValid($0.identifier) }.map { record in
                let attached = record.runtimeIdentifier.flatMap { list.devices[$0] } ?? []
                return SimulatorRuntime(
                    id: record.identifier,
                    name: record.runtimeIdentifier.flatMap { names[$0] } ?? record.version ?? record.identifier,
                    size: record.sizeBytes ?? 0,
                    lastUsed: date(record.lastUsedAt),
                    isDeletable: record.deletable ?? false,
                    isDeleting: record.state == "Deleting",
                    deviceCount: attached.count,
                    isInUse: attached.contains { $0.state != shutDownState }
                )
            }
            .sorted { ($1.size, $0.name) < ($0.size, $1.name) },
            devices: list.devices.flatMap { runtime, devices in
                devices.filter { isValid($0.udid) }.map { device in
                    SimulatorDevice(
                        id: device.udid,
                        name: device.name,
                        runtimeName: names[runtime] ?? name(ofRuntime: runtime, version: nil),
                        size: device.dataPathSize,
                        lastUsed: date(device.lastBootedAt ?? device.lastUsedAt),
                        isAvailable: device.isAvailable ?? true,
                        isShutDown: device.state == shutDownState
                    )
                }
            }
            .sorted { ($1.size ?? 0, $0.name, $0.id) < ($0.size ?? 0, $1.name, $1.id) }
        )
    }

    private static func name(ofRuntime identifier: String, version: String?) -> String {
        let parts = identifier.split(separator: ".").last?.split(separator: "-") ?? []
        guard let platform = parts.first, parts.count > 1 else { return identifier }
        return "\(platform) \(version ?? parts.dropFirst().joined(separator: "."))"
    }

    private static func date(_ text: String?) -> Date? {
        text.flatMap { try? Date($0, strategy: .iso8601) }
    }

    private static func isValid(_ identifier: String) -> Bool {
        UUID(uuidString: identifier) != nil
    }

    private func delete(_ arguments: [String]) async throws {
        let result = try await run(arguments)
        guard result.status == 0 else {
            throw SimulatorError.commandFailed(result.errorText.trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }

    private func run(_ arguments: [String]) async throws -> CommandResult {
        try await runner.run(Command(
            executable: developerDirectory.appending(path: "usr/bin/simctl"),
            arguments: arguments,
            environment: [
                "DEVELOPER_DIR": developerDirectory.path,
                "HOME": FileManager.default.homeDirectoryForCurrentUser.path,
                "PATH": "/usr/bin:/bin:/usr/sbin:/sbin",
            ]
        ))
    }
}
