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
    @ObservationIgnored private var currentTask: Task<Bool, Never>?

    func append(_ text: String) {
        lines.append(Line(id: nextID, text: text))
        nextID += 1
        if lines.count > Self.maximumLines { lines.removeFirst(lines.count - Self.maximumLines) }
    }

    func clear() {
        lines = []
        isExpanded = false
    }

    @discardableResult
    func start(inBackground: Bool = false, _ operation: @escaping @MainActor () async throws -> Void) -> Task<Bool, Never>? {
        guard !isRunning else { return nil }
        isRunning = true
        if !inBackground { isExpanded = true }
        let task = Task {
            var hasSucceeded = false
            do {
                try await operation()
                hasSucceeded = true
                append(String(localized: "Terminé"))
            } catch is CancellationError {
                append(String(localized: "Opération interrompue"))
            } catch {
                append(String(localized: "Erreur : \(error.localizedDescription)"))
            }
            isRunning = false
            return hasSucceeded
        }
        currentTask = task
        return task
    }

    func cancel() {
        currentTask?.cancel()
    }
}
