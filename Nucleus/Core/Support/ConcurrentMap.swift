import Foundation

extension Collection where Element: Sendable {
    package func concurrentCompactMap<Output: Sendable>(
        limit: Int = ProcessInfo.processInfo.activeProcessorCount,
        progress: WorkProgress? = nil,
        _ transform: @escaping @Sendable (Element) async -> Output?
    ) async -> [Output] {
        progress?.start(.items, total: Int64(count))
        return await withTaskGroup(of: (Int, Output?).self) { group in
            var iterator = enumerated().makeIterator()
            var results: [(Int, Output)] = []

            func scheduleNext() {
                guard let (index, element) = iterator.next() else { return }
                group.addTask { (index, await transform(element)) }
            }

            for _ in 0 ..< Swift.max(1, limit) { scheduleNext() }
            while let (index, output) = await group.next() {
                progress?.advance()
                if let output { results.append((index, output)) }
                scheduleNext()
            }
            return results.sorted { $0.0 < $1.0 }.map(\.1)
        }
    }
}
