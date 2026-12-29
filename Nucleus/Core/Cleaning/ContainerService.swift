import Foundation

package enum ContainerEngine: String, CaseIterable, Identifiable, Sendable {
    case docker
    case podman

    package var id: Self { self }

    package var name: String {
        switch self {
        case .docker: "Docker"
        case .podman: "Podman"
        }
    }

    package func locateExecutable() -> URL? {
        ["/usr/local/bin/", "/opt/homebrew/bin/", "/opt/podman/bin/"]
            .map { $0 + rawValue }
            .first(where: FileManager.default.isExecutableFile)
            .map { URL(filePath: $0) }
    }
}

package enum ContainerResource: String, CaseIterable, Sendable {
    case images = "Images"
    case buildCache = "Build Cache"
    case containers = "Containers"
    case volumes = "Local Volumes"

    package var title: LocalizedStringResource {
        switch self {
        case .images: "Images"
        case .buildCache: "Cache de construction"
        case .containers: "Conteneurs"
        case .volumes: "Volumes"
        }
    }

    package var pruneArguments: [String]? {
        switch self {
        case .images: ["image", "prune", "--all", "--force"]
        case .buildCache: ["builder", "prune", "--all", "--force"]
        case .containers, .volumes: nil
        }
    }
}

package struct ContainerUsage: Identifiable, Hashable, Sendable {
    package let resource: ContainerResource
    package let size: String
    package let reclaimable: String

    package var id: ContainerResource { resource }
}

package enum ContainerError: DescribedError, Sendable {
    case unsupported(ContainerEngine)
    case pruneFailed(ContainerEngine)
    case logsUnavailable(ContainerEngine)

    package var message: LocalizedStringResource {
        switch self {
        case let .unsupported(engine): "\(engine.name) est introuvable ou cette ressource ne peut pas être nettoyée"
        case let .pruneFailed(engine): "\(engine.name) n'a pas terminé le nettoyage"
        case let .logsUnavailable(engine): "\(engine.name) n'a pas donné le journal de ce conteneur"
        }
    }
}

package struct ContainerService: Identifiable, Sendable {
    package let engine: ContainerEngine
    private let executable: URL?
    let runner: any CommandRunning

    package var isInstalled: Bool { executable != nil }
    package var id: ContainerEngine { engine }

    package init(engine: ContainerEngine, runner: any CommandRunning = ProcessRunner()) {
        self.init(engine: engine, executable: engine.locateExecutable(), runner: runner)
    }

    package init(engine: ContainerEngine, executable: URL?, runner: any CommandRunning) {
        self.engine = engine
        self.executable = executable
        self.runner = runner
    }

    package func usage() async -> [ContainerUsage]? {
        guard let command = command(["system", "df", "--format", "json"], timeout: .seconds(60)),
              let result = try? await runner.run(command), result.status == 0
        else { return nil }
        return Self.parseUsage(result.output)
    }

    package func prune(_ resource: ContainerResource, dryRun: Bool, onLine: @Sendable (String) async -> Void) async throws {
        guard let arguments = resource.pruneArguments, let command = command(arguments) else { throw ContainerError.unsupported(engine) }
        await onLine("$ \(engine.rawValue) " + arguments.joined(separator: " "))
        if dryRun {
            await onLine(String(localized: "Simulation : commande non exécutée"))
            return
        }
        guard try await runner.run(command, onLine: onLine) == 0 else { throw ContainerError.pruneFailed(engine) }
    }

    static func parseUsage(_ data: Data) -> [ContainerUsage] {
        struct Line: Decodable {
            let type: String
            let size: String
            let reclaimable: String

            enum CodingKeys: String, CodingKey {
                case type = "Type"
                case size = "Size"
                case reclaimable = "Reclaimable"
            }
        }
        let decoder = JSONDecoder()
        let lines = (try? decoder.decode([Line].self, from: data))
            ?? data.split(separator: UInt8(ascii: "\n")).compactMap { try? decoder.decode(Line.self, from: Data($0)) }
        return lines.compactMap { line in
            ContainerResource(rawValue: line.type).map { ContainerUsage(resource: $0, size: line.size, reclaimable: line.reclaimable) }
        }
    }

    func command(_ arguments: [String], timeout: Duration? = nil) -> Command? {
        executable.map { executable in
            Command(executable: executable, arguments: arguments, environment: [
                "HOME": FileManager.default.homeDirectoryForCurrentUser.path,
                "PATH": executable.deletingLastPathComponent().path + ":/usr/bin:/bin",
            ], timeout: timeout)
        }
    }
}
