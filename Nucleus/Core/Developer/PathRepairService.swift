import Foundation

package enum PathRepairError: DescribedError, Equatable, Sendable {
    case changed
    case restored

    package var message: LocalizedStringResource {
        switch self {
        case .changed: "Votre PATH a changé entre-temps. Actualisez, puis recommencez."
        case .restored: "Le reste du PATH aurait changé : votre fichier a été remis comme avant."
        }
    }
}

package struct PathRepairService: Sendable {
    private let inspector: EnvironmentInspector
    private let configuration: ConfigurationService

    package init(inspector: EnvironmentInspector = EnvironmentInspector(), configuration: ConfigurationService) {
        self.inspector = inspector
        self.configuration = configuration
    }

    package func remove(_ entry: PathEntry, dryRun: Bool) async throws {
        let current = try await inspector.report().path
        guard let removal = entry.removal, current.contains(entry) else { throw PathRepairError.changed }
        guard let change = try await configuration.remove(removal, dryRun: dryRun) else { return }
        let expected = current.filter { $0.id != entry.id }.map(\.path)
        guard let updated = try? await inspector.report().path, updated.map(\.path) == expected else {
            try await configuration.undo(change, dryRun: false)
            throw PathRepairError.restored
        }
    }
}
