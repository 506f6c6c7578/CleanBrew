import Foundation
import os

package final class WorkProgress: Sendable {
    package enum Unit: Hashable, Sendable {
        case items
        case files
        case bytes
    }

    package struct Snapshot: Hashable, Sendable {
        package fileprivate(set) var unit = Unit.items
        package fileprivate(set) var completed: Int64 = 0
        package fileprivate(set) var total: Int64?

        package var fraction: Double? {
            guard let total, total > 0 else { return nil }
            return min(1, Double(completed) / Double(total))
        }
    }

    private let state = OSAllocatedUnfairLock(initialState: Snapshot())

    package init() {}

    package var snapshot: Snapshot { state.withLock { $0 } }

    package func start(_ unit: Unit, total: Int64? = nil) {
        state.withLock { $0 = Snapshot(unit: unit, total: total) }
    }

    package func advance(by amount: Int64 = 1) {
        state.withLock { $0.completed += amount }
    }
}
