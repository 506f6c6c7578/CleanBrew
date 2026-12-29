import NucleusCore
import Observation

@MainActor
@Observable
final class ScanModel<Value: Sendable> {
    private(set) var value: Value?
    private(set) var problem: (any Error)?
    private(set) var progress: WorkProgress?
    @ObservationIgnored private let page: AppPage

    init(page: AppPage) {
        self.page = page
    }

    var isScanning: Bool { progress != nil }
    var hasScanned: Bool { value != nil || problem != nil }

    func scan(_ state: AppState, _ operation: @escaping @MainActor (WorkProgress) async throws -> Value) async {
        guard !isScanning else { return }
        let progress = WorkProgress()
        self.progress = progress
        let work = BackgroundWork(page: page, progress: progress)
        state.begin(work)
        do {
            value = try await Task { try await operation(progress) }.value
            problem = nil
        } catch {
            value = nil
            problem = error
        }
        self.progress = nil
        state.end(work, with: work.scanResult(isFailure: problem != nil))
    }

    func update(_ transform: (Value) -> Value) {
        value = value.map(transform)
    }
}
