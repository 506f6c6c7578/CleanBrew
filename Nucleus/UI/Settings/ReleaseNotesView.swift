import SwiftUI

struct ReleaseNotesView: View {
    private static let contentWidth: CGFloat = 640

    @State private var version = ReleaseNotes.history.first?.version

    var body: some View {
        VStack(spacing: 0) {
            if let notes = ReleaseNotes.history.first(where: { $0.version == version }) {
                versions
                ScrollView {
                    VStack(alignment: .leading, spacing: 24) {
                        Text("Nouveautés de la version \(notes.version)").font(.largeTitle.bold())
                        ReleaseNotesText(notes: notes)
                    }
                    .textSelection(.enabled)
                    .aligned(to: Self.contentWidth)
                    .padding(.vertical, 28)
                }
                .id(notes.id)
            } else {
                EmptyStateView(title: "Aucune note de version", symbol: "doc.text")
            }
        }
        .frame(minWidth: 520, maxWidth: .infinity, minHeight: 420, maxHeight: .infinity)
        .background(.canvas)
    }

    private var versions: some View {
        ScrollView(.horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text("Nucleus").foregroundStyle(.secondary)
                ForEach(ReleaseNotes.history) { notes in
                    if notes.id != ReleaseNotes.history.first?.id {
                        Text(verbatim: "/").foregroundStyle(.tertiary).accessibilityHidden(true)
                    }
                    VersionButton(version: notes.version, isSelected: notes.version == version) { version = notes.version }
                }
            }
        }
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        .aligned(to: Self.contentWidth)
        .padding(.top, 12)
    }
}

private struct VersionButton: View {
    let version: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(version)
                .fontWeight(isSelected ? .semibold : .regular)
                .monospacedDigit()
                .foregroundStyle(isSelected ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
                .padding(.vertical, 8)
                .overlay(alignment: .bottom) {
                    Circle().fill(.brand).frame(width: 4, height: 4).opacity(isSelected ? 1 : 0)
                }
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Version \(version)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private extension View {
    func aligned(to width: CGFloat) -> some View {
        frame(maxWidth: width, alignment: .leading)
            .padding(.horizontal, 32)
            .frame(maxWidth: .infinity)
    }
}

struct ReleaseNotesLayout<Footer: View>: View {
    let title: LocalizedStringResource
    let subtitle: LocalizedStringResource
    let notes: ReleaseNotes
    @ViewBuilder let footer: Footer

    var body: some View {
        VStack(spacing: 20) {
            AppIcon(url: Bundle.main.bundleURL, length: 72)
            VStack(spacing: 6) {
                Text(title).font(.title2.weight(.semibold))
                Text(subtitle).foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.center)
            ScrollView {
                ReleaseNotesText(notes: notes)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(20)
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(height: 320)
            .card()
            footer
                .controlSize(.large)
                .frame(maxWidth: .infinity, minHeight: 40)
        }
        .padding(24)
        .frame(width: 620)
    }
}

private struct ReleaseNotesText: View {
    let notes: ReleaseNotes

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(Array(notes.lines.enumerated()), id: \.offset) { index, line in
                ReleaseNotesRow(line: line).padding(.top, line.style == .heading && index > 0 ? 16 : 0)
            }
        }
        .font(.system(size: 14))
        .lineSpacing(4)
    }
}

private struct ReleaseNotesRow: View {
    let line: ReleaseNotes.Line

    var body: some View {
        switch line.style {
        case .heading:
            Text(line.text).font(.title3.weight(.semibold))
        case .item:
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(verbatim: "•").foregroundStyle(.secondary).accessibilityHidden(true)
                Text(line.text).fixedSize(horizontal: false, vertical: true)
            }
        case .paragraph:
            Text(line.text).fixedSize(horizontal: false, vertical: true)
        }
    }
}
