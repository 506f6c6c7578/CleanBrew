import AppKit
import CleanBrewCore
import SwiftUI

struct SizeText: View {
    let size: Int64?

    var body: some View {
        Text(size.map { $0.formatted(.byteCount(style: .file)) } ?? "—")
            .monospacedDigit()
            .foregroundStyle(.secondary)
    }
}

extension Int {
    func counted(_ singular: String) -> String {
        "\(self) \(singular)" + (self > 1 ? "s" : "")
    }
}

struct SectionBar<Tab: Hashable & Identifiable, Accessory: View>: View {
    let tabs: [Tab]
    @Binding var selection: Tab
    let title: (Tab) -> String
    @ViewBuilder let accessory: Accessory

    var body: some View {
        HStack(spacing: 12) {
            Picker("Affichage", selection: $selection) {
                ForEach(tabs) { Text(title($0)).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            Spacer(minLength: 0)
            accessory
        }
        .frame(minHeight: 28)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        Divider()
    }
}

struct AppIcon: View {
    let url: URL
    var length: CGFloat = 20

    var body: some View {
        Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
            .resizable()
            .frame(width: length, height: length)
            .accessibilityHidden(true)
    }
}

struct Badge: View {
    let text: String
    let color: Color

    var body: some View {
        Text(text)
            .font(.caption.weight(.medium))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(color.opacity(0.16), in: .capsule)
            .foregroundStyle(color)
            .fixedSize()
    }
}

extension AppSource {
    var color: Color {
        switch self {
        case .homebrew: .orange
        case .appStore: .blue
        case .manual: .secondary
        }
    }
}

extension Confidence {
    var color: Color {
        switch self {
        case .exact: .green
        case .probable: .orange
        case .weak: .secondary
        }
    }

    var title: String {
        switch self {
        case .exact: "Correspondance certaine"
        case .probable: "Correspondance probable"
        case .weak: "À vérifier vous-même"
        }
    }
}

