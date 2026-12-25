import Foundation

extension Sequence where Element: Sendable {
    package func concurrentCompactMap<Output: Sendable>(
        limit: Int = ProcessInfo.processInfo.activeProcessorCount,
        _ transform: @escaping @Sendable (Element) async -> Output?
    ) async -> [Output] {
        await withTaskGroup(of: (Int, Output?).self) { group in
            var iterator = enumerated().makeIterator()
            var results: [(Int, Output)] = []

            func scheduleNext() {
                guard let (index, element) = iterator.next() else { return }
                group.addTask { (index, await transform(element)) }
            }

            for _ in 0 ..< Swift.max(1, limit) { scheduleNext() }
            while let (index, output) = await group.next() {
                if let output { results.append((index, output)) }
                scheduleNext()
            }
            return results.sorted { $0.0 < $1.0 }.map(\.1)
        }
    }
}
