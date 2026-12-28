import Foundation
import NucleusCore
import Observation

enum KeyboardCleaningLimit: Int, CaseIterable, Identifiable {
    case oneMinute = 1
    case twoMinutes = 2
    case fiveMinutes = 5
    case tenMinutes = 10

    var id: Self { self }
    var duration: Duration { .seconds(rawValue * 60) }
}

@MainActor
@Observable
final class KeyboardCleaningModel {
    private static let checkInterval: Duration = .milliseconds(50)
    private static let releaseDelay: Duration = .seconds(2)

    private(set) var endDate: Date?
    private(set) var isUnlocking = false

    @ObservationIgnored private var gesture = UnlockGesture()
    @ObservationIgnored private let curtain = KeyboardCleaningCurtain()
    @ObservationIgnored private lazy var blocker = InputBlocker { [weak self] event in
        self?.update { $0.handle(event) }
    } onInterruption: { [weak self] in
        self?.update { $0 = UnlockGesture() }
    }

    var isCleaning: Bool { endDate != nil }

    func start(_ state: AppState) {
        guard !isCleaning else { return }
        update { $0 = UnlockGesture() }
        do {
            try blocker.start()
        } catch {
            return state.report(error, title: "Nettoyage impossible")
        }
        let limit = state.settings.keyboardCleaningLimit.duration
        endDate = .now.addingTimeInterval(TimeInterval(limit.components.seconds))
        let activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleDisplaySleepDisabled], reason: "Keyboard cleaning")
        Task {
            await waitForEnd(until: .now + limit)
            curtain.open()
            await waitForRelease(until: .now + Self.releaseDelay)
            blocker.stop()
            ProcessInfo.processInfo.endActivity(activity)
            endDate = nil
            isUnlocking = false
        }
    }

    private func waitForEnd(until limit: ContinuousClock.Instant) async {
        while ContinuousClock.now < limit, !gesture.isComplete(), LoginSession.isInUse, !InputBlocker.isKeyboardReserved {
            curtain.close(over: self)
            try? await Task.sleep(for: Self.checkInterval)
        }
    }

    private func waitForRelease(until limit: ContinuousClock.Instant) async {
        while ContinuousClock.now < limit, !gesture.areKeysReleased, LoginSession.isInUse, !InputBlocker.isKeyboardReserved {
            try? await Task.sleep(for: Self.checkInterval)
        }
    }

    private func update(_ change: (inout UnlockGesture) -> Void) {
        change(&gesture)
        if isUnlocking != gesture.isHeld { isUnlocking = gesture.isHeld }
    }
}
