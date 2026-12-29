import Charts
import NucleusCore
import Observation
import SwiftUI

@MainActor
@Observable
private final class SystemLoadModel {
    struct Sample: Identifiable {
        let id: Int
        let usage: Double
    }

    private static let maximumSamples = 60
    private static let interval = Duration.seconds(2)

    private(set) var samples: [Sample] = []
    private(set) var memory: MemoryUsage?

    func follow() async {
        var previous = ProcessorTime.current()
        while !Task.isCancelled {
            memory = .current()
            guard (try? await Task.sleep(for: Self.interval)) != nil else { return }
            let current = ProcessorTime.current()
            if let previous, let usage = current?.usage(since: previous) { append(usage) }
            previous = current
        }
    }

    private func append(_ usage: Double) {
        samples = (samples + [Sample(id: (samples.last?.id ?? -1) + 1, usage: usage)]).suffix(Self.maximumSamples)
    }
}

struct SystemLoadTile: View {
    private static let timeLabel = String(localized: "Date")
    private static let usageLabel = String(localized: "Processeur et mémoire")

    @State private var model = SystemLoadModel()

    var body: some View {
        StatTile(title: "Processeur et mémoire", value: value, detail: detail, symbol: "cpu") { curve.frame(maxWidth: 90, maxHeight: 26) }
            .taskWhileVisible { await model.follow() }
    }

    private var value: String {
        [model.samples.last?.usage, model.memory?.fraction]
            .map { $0?.formatted(.percent.precision(.fractionLength(0))) ?? "—" }
            .joined(separator: " · ")
    }

    private var detail: String? {
        model.memory.map { memory in
            let sizes = [memory.used, memory.total].map { $0.formatted(.byteCount(style: .memory)) }
            return String(localized: "\(sizes[0]) de mémoire utilisés sur \(sizes[1])")
        }
    }

    private var curve: some View {
        Chart(model.samples) { sample in
            AreaMark(x: .value(Self.timeLabel, sample.id), y: .value(Self.usageLabel, sample.usage)).foregroundStyle(.brandSoft.opacity(0.18))
            LineMark(x: .value(Self.timeLabel, sample.id), y: .value(Self.usageLabel, sample.usage))
                .lineStyle(StrokeStyle(lineWidth: 1.5))
                .foregroundStyle(.brandSoft)
        }
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .chartXScale(domain: firstIndex ... max(lastIndex, firstIndex + 1))
        .chartYScale(domain: 0 ... 1)
        .accessibilityHidden(true)
    }

    private var firstIndex: Int { model.samples.first?.id ?? 0 }
    private var lastIndex: Int { model.samples.last?.id ?? 0 }
}
