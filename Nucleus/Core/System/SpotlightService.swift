import Foundation

package struct SpotlightVolume: Identifiable, Hashable, Sendable {
    package enum Indexing: Sendable {
        case enabled
        case disabled
        case unknown
    }

    package let path: String
    package let indexing: Indexing

    package var id: String { path }
    package var isStartupVolume: Bool { path == "/" }

    package var name: String {
        (try? URL(filePath: path).resourceValues(forKeys: [.volumeLocalizedNameKey]))?.volumeLocalizedName ?? path
    }
}

package enum SpotlightError: DescribedError, Sendable {
    case unavailable
    case changed
    case rebuildFailed

    package var message: LocalizedStringResource {
        switch self {
        case .unavailable: "macOS n'a pas fourni l'état de Spotlight"
        case .changed: "Ce volume n'est plus disponible ou n'est plus indexé"
        case .rebuildFailed: "Spotlight a refusé de reconstruire cet index"
        }
    }
}

package struct SpotlightService: Sendable {
    private static let mdutil = URL(filePath: "/usr/bin/mdutil")
    private static let startupPaths = ["/", "/System/Volumes/Data"]

    private let runner: any CommandRunning
    private let administrator: AdministratorRunner

    package init(runner: any CommandRunning = ProcessRunner()) {
        self.runner = runner
        administrator = AdministratorRunner(runner: runner)
    }

    package func volumes() async throws -> [SpotlightVolume] {
        let volumes = Self.parse(try await runner.run(Command(executable: Self.mdutil, arguments: ["-s", "-a"], timeout: .seconds(20))).outputText)
        guard !volumes.isEmpty else { throw SpotlightError.unavailable }
        return volumes
    }

    package func rebuildIndex(of volume: SpotlightVolume) async throws {
        guard try await volumes().contains(where: { $0.path == volume.path && $0.indexing == .enabled }) else { throw SpotlightError.changed }
        let output = try await administrator.run(
            [[Self.mdutil.path, "-E"] + (volume.isStartupVolume ? Self.startupPaths : [volume.path])],
            sequence: .stopAtFirstFailure,
            prompt: "Nucleus veut reconstruire l'index de Spotlight."
        )
        guard !output.contains("Error:") else { throw SpotlightError.rebuildFailed }
    }

    static func parse(_ output: String) -> [SpotlightVolume] {
        let lines = output.split(separator: "\n")
        return zip(lines, lines.dropFirst()).compactMap { header, status in
            guard header.hasPrefix("/"), header.hasSuffix(":"), !status.hasPrefix("/") else { return nil }
            let path = String(header.dropLast())
            guard path == "/" || path.hasPrefix("/Volumes/") else { return nil }
            return SpotlightVolume(path: path, indexing: indexing(from: status))
        }
    }

    private static func indexing(from status: Substring) -> SpotlightVolume.Indexing {
        if status.contains("Indexing enabled") { return .enabled }
        return status.localizedCaseInsensitiveContains("disabled") ? .disabled : .unknown
    }
}
