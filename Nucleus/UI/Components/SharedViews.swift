import AppKit
import NucleusCore
import SwiftUI

struct SizeText: View {
    let size: Int64?

    var body: some View {
        Text(size.map { $0.formatted(.byteCount(style: .file)) } ?? "—")
            .monospacedDigit()
            .foregroundStyle(.secondary)
    }
}

struct SectionBar<Tab: Hashable & Identifiable, Accessory: View>: View {
    let tabs: [Tab]
    @Binding var selection: Tab
    let title: (Tab) -> LocalizedStringResource
    @ViewBuilder let accessory: Accessory

    var body: some View {
        ViewThatFits(in: .horizontal) {
            bar(.segmented)
            bar(.menu)
        }
        .frame(minHeight: 28)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        Divider()
    }

    private func bar(_ style: some PickerStyle) -> some View {
        HStack(spacing: 12) {
            Picker("Affichage", selection: $selection) {
                ForEach(tabs) { Text(title($0)).tag($0) }
            }
            .pickerStyle(style)
            .tint(.brand)
            .labelsHidden()
            .fixedSize()
            Spacer(minLength: 0)
            accessory
        }
    }
}

struct SectionHeader<Accessory: View>: View {
    let explanation: LocalizedStringResource
    @ViewBuilder let accessory: Accessory

    var body: some View {
        HStack(spacing: 16) {
            Text(explanation)
                .font(.callout)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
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

struct ProcessIcon: View {
    let application: URL?

    var body: some View {
        if let application {
            AppIcon(url: application, length: 24)
        } else {
            Image(systemName: "terminal").foregroundStyle(.secondary).frame(width: 24).accessibilityHidden(true)
        }
    }
}

struct Badge: View {
    private let text: Text
    private let color: Color

    init(text: LocalizedStringResource, color: Color) {
        self.text = Text(text)
        self.color = color
    }

    init(verbatim text: String, color: Color) {
        self.text = Text(verbatim: text)
        self.color = color
    }

    var body: some View {
        text
            .font(.caption.weight(.medium))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(color.opacity(0.16), in: .capsule)
            .foregroundStyle(color)
            .fixedSize()
    }
}

struct KeyCaps: View {
    let keys: [String]

    var body: some View {
        HStack(spacing: 4) {
            ForEach(keys, id: \.self) { key in
                Text(key)
                    .font(.caption.weight(.medium))
                    .frame(minWidth: 12)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(.quaternary, in: .rect(cornerRadius: 5))
            }
        }
    }
}

extension AppSource {
    var color: Color {
        switch self {
        case .homebrew: .caution
        case .appStore: .brandSoft
        case .manual: .secondary
        }
    }
}

extension Confidence {
    var color: Color {
        switch self {
        case .exact: .safe
        case .probable: .caution
        case .weak: .critical
        }
    }

    var title: LocalizedStringResource {
        switch self {
        case .exact: "Correspondance certaine"
        case .probable: "Correspondance probable"
        case .weak: "À vérifier vous-même"
        }
    }
}

extension AppSignature.Trust {
    var label: LocalizedStringResource {
        switch self {
        case .invalid: "Signature invalide"
        case .unsigned: "Sans signature"
        case .unidentified: "Développeur non identifié"
        case .developerID: "Notarisation non confirmée"
        case .notarized: "Notariée"
        case .appStore: "App Store"
        case .apple: "Apple"
        }
    }

    var color: Color {
        switch self {
        case .invalid, .unsigned: .critical
        case .unidentified, .developerID: .caution
        case .notarized, .appStore, .apple: .safe
        }
    }
}
