import Foundation

package enum DockerResource: String, CaseIterable, Sendable {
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

package struct DockerUsage: Identifiable, Hashable, Sendable {
    package let resource: DockerResource
    package let size: String
    package let reclaimable: String

    package var id: DockerResource { resource }
}

package enum DockerError: DescribedError, Sendable {
    case unsupported
    case pruneFailed

    package var message: LocalizedStringResource {
        switch self {
        case .unsupported: "Docker est introuvable ou cette ressource ne peut pas être nettoyée"
        case .pruneFailed: "Docker n'a pas terminé le nettoyage"
        }
    }
}

package struct DockerService: Sendable {
    private let executable: URL?
    private let runner: any CommandRunning

    package init(executable: URL? = DockerService.locateExecutable(), runner: any CommandRunning = ProcessRunner()) {
        self.executable = executable
        self.runner = runner
    }

    package static func locateExecutable() -> URL? {
        ["/usr/local/bin/docker", "/opt/homebrew/bin/docker"]
            .first(where: FileManager.default.isExecutableFile)
            .map { URL(filePath: $0) }
    }

    package func usage() async -> [DockerUsage]? {
        guard let command = command(["system", "df", "--format", "json"]),
              let result = try? await runner.run(command), result.status == 0
        else { return nil }
        return Self.parseUsage(result.output)
    }

    package func prune(_ resource: DockerResource, dryRun: Bool, onLine: @Sendable (String) async -> Void) async throws {
        guard let arguments = resource.pruneArguments, let command = command(arguments) else { throw DockerError.unsupported }
        await onLine("$ docker " + arguments.joined(separator: " "))
        if dryRun {
            await onLine(String(localized: "Simulation : commande non exécutée"))
            return
        }
        guard try await runner.run(command, onLine: onLine) == 0 else { throw DockerError.pruneFailed }
    }

    static func parseUsage(_ data: Data) -> [DockerUsage] {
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
        return data.split(separator: UInt8(ascii: "\n")).compactMap { line in
            guard let line = try? JSONDecoder().decode(Line.self, from: Data(line)),
                  let resource = DockerResource(rawValue: line.type)
            else { return nil }
            return DockerUsage(resource: resource, size: line.size, reclaimable: line.reclaimable)
        }
    }

    private func command(_ arguments: [String]) -> Command? {
        executable.map { executable in
            Command(executable: executable, arguments: arguments, environment: [
                "HOME": FileManager.default.homeDirectoryForCurrentUser.path,
                "PATH": executable.deletingLastPathComponent().path + ":/usr/bin:/bin",
            ])
        }
    }
}
