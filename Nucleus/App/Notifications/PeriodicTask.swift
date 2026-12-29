import Foundation
import NucleusCore

@MainActor
final class PeriodicTask {
    private let name: String
    private let interval: TimeInterval
    private var scheduler: NSBackgroundActivityScheduler?

    init(name: String, interval: TimeInterval) {
        self.name = name
        self.interval = interval
    }

    func start(_ action: @escaping @MainActor () async -> Void) {
        guard scheduler == nil else { return }
        let scheduler = NSBackgroundActivityScheduler(identifier: "\(StoredPreferences.applicationIdentifier).\(name)")
        scheduler.repeats = true
        scheduler.interval = interval
        scheduler.qualityOfService = .background
        scheduler.schedule { completion in
            Task {
                await action()
                completion(.finished)
            }
        }
        self.scheduler = scheduler
    }

    func stop() {
        scheduler?.invalidate()
        scheduler = nil
    }

    static func isDue(since date: Date?, every period: TimeInterval, now: Date = .now) -> Bool {
        date.map { now.timeIntervalSince($0) >= period } ?? true
    }
}
