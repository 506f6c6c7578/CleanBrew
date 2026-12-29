import SwiftUI

struct TileGrid<Content: View>: View {
    private static var spacing: CGFloat { 12 }

    var columnCount: Int?
    @ViewBuilder let content: Content

    var body: some View {
        LazyVGrid(columns: columns, spacing: Self.spacing) { content }
    }

    private var columns: [GridItem] {
        guard let columnCount else { return [GridItem(.adaptive(minimum: 170), spacing: Self.spacing)] }
        return Array(repeating: GridItem(.flexible(), spacing: Self.spacing), count: columnCount)
    }
}

struct StatTile<Accessory: View>: View {
    let title: LocalizedStringResource
    let value: String
    let detail: String?
    let symbol: String
    let color: Color
    let accessory: Accessory

    init(
        title: LocalizedStringResource, value: String, detail: String? = nil, symbol: String, color: Color = .brandSoft,
        @ViewBuilder accessory: () -> Accessory = { EmptyView() }
    ) {
        self.title = title
        self.value = value
        self.detail = detail
        self.symbol = symbol
        self.color = color
        self.accessory = accessory()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label { Text(title) } icon: { Image(systemName: symbol).foregroundStyle(color) }
                .font(.callout)
                .foregroundStyle(.secondary)
            HStack(spacing: 12) {
                Text(value).font(.title.weight(.semibold)).monospacedDigit().contentTransition(.numericText()).layoutPriority(1)
                Spacer(minLength: 0)
                accessory
            }
            Text(detail ?? " ").font(.caption).foregroundStyle(.secondary)
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .card()
        .accessibilityElement(children: .combine)
    }
}

struct TileButton<Tile: View>: View {
    @State private var isHovered = false
    var isSelected = false
    let action: () -> Void
    @ViewBuilder let tile: Tile

    var body: some View {
        Button(action: action) {
            tile
                .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(.brand.opacity(isSelected ? 1 : isHovered ? 0.4 : 0), lineWidth: 1.5) }
                .contentShape(.rect(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .animates(isHovered)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

struct FilterTile: Identifiable {
    let id: Int
    let title: LocalizedStringResource
    let count: Int
    let symbol: String
    var color = Color.brandSoft
}

struct FilterTiles: View {
    let tiles: [FilterTile]
    @Binding var selection: Int

    var body: some View {
        HStack(spacing: 12) {
            ForEach(tiles) { tile in
                TileButton(isSelected: selection == tile.id) { selection = tile.id } tile: {
                    VStack(alignment: .leading, spacing: 4) {
                        Label { Text(tile.title) } icon: { Image(systemName: tile.symbol).foregroundStyle(tile.color) }
                            .font(.callout)
                            .foregroundStyle(.secondary)
                        Text(tile.count, format: .number).font(.title2.weight(.semibold)).monospacedDigit()
                    }
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .card()
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }
}

struct CardSection<Item: Identifiable, Row: View>: View {
    let title: LocalizedStringResource
    let items: [Item]
    var showAll: (() -> Void)?
    @ViewBuilder let row: (Item) -> Row

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(title).font(.headline)
                Spacer(minLength: 8)
                if let showAll { Button("Tout afficher", action: showAll).controlSize(.small) }
            }
            VStack(spacing: 0) {
                ForEach(items) { item in
                    VStack(spacing: 0) {
                        if item.id != items.first?.id { Divider() }
                        row(item)
                    }
                }
            }
            .card()
        }
    }
}

struct CardRow<Trailing: View>: View {
    let symbol: String
    let color: Color
    let title: String
    let detail: String
    var detailLimit: Int?
    @ViewBuilder let trailing: Trailing

    var body: some View {
        HStack(spacing: 12) {
            SymbolTile(symbol: symbol, color: color)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).fontWeight(.medium)
                Text(detail)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .lineLimit(detailLimit)
                    .truncationMode(.middle)
            }
            Spacer(minLength: 8)
            trailing
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .contentShape(.rect)
    }
}
