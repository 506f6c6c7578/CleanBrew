import SwiftUI

struct SegmentBar: View {
    struct Part: Identifiable {
        let title: LocalizedStringResource
        let size: Int64
        let color: Color

        var id: String { title.key }
    }

    private static let gap: CGFloat = 2
    private static let minimumWidth: CGFloat = 3

    let parts: [Part]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            GeometryReader { geometry in
                HStack(spacing: Self.gap) {
                    ForEach(visible) { part in
                        Rectangle().fill(part.color).frame(width: width(of: part, in: geometry.size.width))
                    }
                }
            }
            .frame(height: 10)
            .clipShape(.capsule)
            .accessibilityHidden(true)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 16) { ForEach(visible, content: legend) }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 230), spacing: 16, alignment: .leading)], alignment: .leading, spacing: 6) {
                    ForEach(visible, content: legend)
                }
            }
            .font(.caption)
        }
        .animates(parts.map(\.size))
    }

    private var visible: [Part] { parts.filter { $0.size > 0 } }
    private var total: Int64 { max(1, visible.reduce(0) { $0 + $1.size }) }

    private func legend(for part: Part) -> some View {
        HStack(spacing: 6) {
            Circle().fill(part.color).frame(width: 8, height: 8).accessibilityHidden(true)
            Text(part.title)
            Text(part.size.formatted(.byteCount(style: .file))).foregroundStyle(.secondary).monospacedDigit()
        }
        .lineLimit(1)
        .accessibilityElement(children: .combine)
    }

    private func width(of part: Part, in length: CGFloat) -> CGFloat {
        let available = length - Self.gap * CGFloat(visible.count - 1)
        return max(Self.minimumWidth, available * CGFloat(part.size) / CGFloat(total))
    }
}
