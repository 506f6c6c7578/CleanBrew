import AppKit
import SwiftUI

enum RowIcon {
    case file(URL)
    case symbol(String, Color)

    static func symbol(_ name: String) -> RowIcon { .symbol(name, .brandSoft) }
}

struct RowIconView: View {
    nonisolated static let length: CGFloat = 28
    nonisolated static let spacing: CGFloat = 12

    let icon: RowIcon

    var body: some View {
        switch icon {
        case let .file(url): AppIcon(url: url, length: Self.length)
        case let .symbol(name, color): SymbolTile(symbol: name, color: color)
        }
    }
}

struct SymbolTile: View {
    let symbol: String
    var color = Color.brandSoft
    var length = RowIconView.length

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: length * 0.46, weight: .medium))
            .foregroundStyle(color)
            .frame(width: length, height: length)
            .background(color.opacity(0.14), in: .rect(cornerRadius: length * 0.25))
            .accessibilityHidden(true)
    }
}

struct ItemRow<Badges: View, Detail: View, Trailing: View>: View {
    let icon: RowIcon
    let title: String
    @ViewBuilder let badges: Badges
    @ViewBuilder let detail: Detail
    @ViewBuilder let trailing: Trailing

    var body: some View {
        HStack(spacing: RowIconView.spacing) {
            RowIconView(icon: icon)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(title).fontWeight(.medium).truncationMode(.middle)
                    badges
                }
                detail.font(.caption).foregroundStyle(.secondary)
            }
            .lineLimit(1)
            Spacer(minLength: 8)
            HStack(spacing: RowIconView.spacing) { trailing }.layoutPriority(1)
        }
        .padding(.vertical, 4)
        .alignmentGuide(.listRowSeparatorLeading) { _ in RowIconView.length + RowIconView.spacing }
    }
}

struct DisclosureChevron: View {
    let isExpanded: Bool

    var body: some View {
        Image(systemName: "chevron.right")
            .font(.caption.weight(.semibold))
            .rotationEffect(.degrees(isExpanded ? 90 : 0))
            .accessibilityHidden(true)
    }
}

struct RowChevron: View {
    var body: some View {
        Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary).accessibilityHidden(true)
    }
}

struct FinderButton: View {
    let url: URL

    var body: some View {
        Button("Afficher dans le Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
    }
}

extension View {
    func accessibilityLabel(_ action: LocalizedStringResource, of item: String) -> some View {
        accessibilityLabel(Text(verbatim: "\(String(localized: action)), \(item)"))
    }
}

extension URL {
    var abbreviatedPath: String { (path as NSString).abbreviatingWithTildeInPath }
}
