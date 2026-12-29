import Charts
import SwiftUI

struct HistoryChart: View {
    struct Point: Identifiable {
        let date: Date
        let value: Double

        var id: Date { date }
    }

    private static let dateLabel = String(localized: "Date")

    @State private var selectedDate: Date?
    let points: [Point]
    let domain: ClosedRange<Double>
    let label: LocalizedStringResource
    let axisFormat: (Double) -> String
    let valueFormat: (Double) -> String

    var body: some View {
        let label = String(localized: label)
        Chart {
            ForEach(points) { point in
                LineMark(x: .value(Self.dateLabel, point.date), y: .value(label, point.value))
                    .lineStyle(StrokeStyle(lineWidth: 2))
                    .foregroundStyle(.brandSoft)
            }
            if let selected {
                RuleMark(x: .value(Self.dateLabel, selected.date))
                    .foregroundStyle(.secondary.opacity(0.4))
                    .annotation(position: .top, overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) { annotation(for: selected) }
                PointMark(x: .value(Self.dateLabel, selected.date), y: .value(label, selected.value))
                    .symbolSize(70)
                    .foregroundStyle(.brandSoft)
            }
        }
        .chartXSelection(value: $selectedDate)
        .chartYScale(domain: domain)
        .chartYAxis {
            AxisMarks { mark in
                AxisGridLine()
                AxisValueLabel { if let value = mark.as(Double.self) { Text(axisFormat(value)) } }
            }
        }
        .frame(height: 190)
        .padding(.top, 28)
    }

    private var selected: Point? {
        selectedDate.flatMap { date in
            points.min { abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date)) }
        }
    }

    private func annotation(for point: Point) -> some View {
        Text([point.date.formatted(date: .abbreviated, time: .omitted), valueFormat(point.value)].joined(separator: " · "))
            .font(.caption)
            .monospacedDigit()
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .card(cornerRadius: 6)
    }
}
