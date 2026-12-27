import SwiftUI

struct CardPlacement {
    let isFront: Bool
    let isCollapsed: Bool
    let waitingCount: Int
}

struct CardStack<Item: Identifiable, Card: View>: View {
    private static var visibleCount: Int { 3 }
    private static var step: CGFloat { 7 }

    let items: [Item]
    let edge: Edge
    @Binding var isExpanded: Bool
    @ViewBuilder let card: (Item, CardPlacement) -> Card

    var body: some View {
        let visible = Array((isExpanded ? items : Array(items.prefix(Self.visibleCount))).enumerated())
        let layout = isExpanded ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(ZStackLayout(alignment: .bottom))
        VStack(alignment: .trailing, spacing: 8) {
            if isExpanded {
                Button("Réduire", systemImage: "chevron.down") { isExpanded = false }
                    .buttonStyle(.plain)
                    .font(.caption.weight(.medium))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .card()
                    .appears(from: nil)
            }
            layout {
                ForEach(visible, id: \.element.id) { index, item in
                    let depth = isExpanded ? 0 : index
                    card(item, placement(at: index))
                        .scaleEffect(x: 1 - CGFloat(depth) * 0.06, anchor: .bottom)
                        .offset(y: CGFloat(depth) * Self.step)
                        .zIndex(-Double(index))
                        .allowsHitTesting(depth == 0)
                        .accessibilityHidden(depth > 0)
                        .appears(from: depth == 0 ? edge : nil)
                }
            }
            .padding(.bottom, isExpanded ? 0 : CGFloat(max(0, visible.count - 1)) * Self.step)
        }
        .animates(items.map(\.id))
        .animates(isExpanded)
        .onChange(of: items.count) { if items.count < 2 { isExpanded = false } }
    }

    private func placement(at index: Int) -> CardPlacement {
        CardPlacement(
            isFront: index == 0,
            isCollapsed: !isExpanded && index > 0,
            waitingCount: isExpanded || index > 0 ? 0 : items.count - 1
        )
    }
}

struct WaitingCount: View {
    let count: Int

    var body: some View {
        if count > 0 {
            Text(verbatim: "+\(count)")
                .font(.caption.weight(.medium))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
        }
    }
}

extension View {
    func collapsed(_ isCollapsed: Bool) -> some View {
        opacity(isCollapsed ? 0 : 1)
            .frame(height: isCollapsed ? 36 : nil, alignment: .top)
            .clipped()
    }
}
