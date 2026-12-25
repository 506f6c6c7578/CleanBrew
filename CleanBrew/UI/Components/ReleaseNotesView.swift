import SwiftUI

struct ReleaseNotesView: View {
    @Environment(\.dismiss) private var dismiss

    let notes: ReleaseNotes

    var body: some View {
        ReleaseNotesLayout(
            title: "Nouveautés de CleanBrew \(notes.version)",
            subtitle: "La mise à jour a été installée.",
            notes: notes
        ) {
            Button("Continuer") { dismiss() }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
        }
    }
}

struct ReleaseNotesLayout<Footer: View>: View {
    let title: String
    let subtitle: String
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
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(Array(notes.lines.enumerated()), id: \.offset) { ReleaseNotesRow(line: $0.element) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(height: 200)
            .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 10))
            footer
                .controlSize(.large)
                .frame(maxWidth: .infinity, minHeight: 40)
        }
        .padding(24)
        .frame(width: 500)
    }
}

private struct ReleaseNotesRow: View {
    let line: ReleaseNotes.Line

    var body: some View {
        switch line.style {
        case .heading:
            Text(line.text).font(.headline)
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
