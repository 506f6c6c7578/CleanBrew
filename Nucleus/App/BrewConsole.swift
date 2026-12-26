import Foundation
import Observation

@MainActor
@Observable
final class BrewConsole {
    struct Line: Identifiable {
        let id: Int
        let text: String
    }

    private static let maximumLines = 2000

    private(set) var lines: [Line] = []
    private(set) var isRunning = false
    var isExpanded = false
    private var nextID = 0
    @ObservationIgnored private var currentTask: Task<Void, Never>?

    func append(_ text: String) {
        lines.append(Line(id: nextID, text: text))
        nextID += 1
        if lines.count > Self.maximumLines { lines.removeFirst(lines.count - Self.maximumLines) }
    }

    func clear() {
        lines = []
        isExpanded = false
    }

    func start(_ operation: @escaping @MainActor () async throws -> Void) {
        guard !isRunning else { return }
        isRunning = true
        isExpanded = true
        currentTask = Task {
            do {
                try await operation()
                append(String(localized: "Terminé"))
            } catch is CancellationError {
                append(String(localized: "Opération interrompue"))
            } catch {
                append(String(localized: "Erreur : \(error.localizedDescription)"))
            }
            isRunning = false
        }
    }

    func cancel() {
        currentTask?.cancel()
    }
}
