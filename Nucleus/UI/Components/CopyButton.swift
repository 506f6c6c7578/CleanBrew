import AppKit
import SwiftUI

struct CopyButton: View {
    private static let confirmationDuration = Duration.seconds(2)

    @State private var copyCount = 0
    @State private var isCopied = false
    let title: LocalizedStringResource
    let text: String
    var item: String?

    var body: some View {
        Button(action: copy) {
            Image(systemName: isCopied ? "checkmark" : "doc.on.doc")
                .fontWeight(isCopied ? .semibold : .regular)
                .foregroundStyle(isCopied ? AnyShapeStyle(.safe) : AnyShapeStyle(.primary))
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 16, height: 16)
        }
        .controlSize(.small)
        .help(Text(label))
        .accessibilityLabel(Text(verbatim: [String(localized: label), item].compactMap { $0 }.joined(separator: ", ")))
        .animates(isCopied)
        .task(id: copyCount) {
            guard isCopied, (try? await Task.sleep(for: Self.confirmationDuration)) != nil else { return }
            isCopied = false
        }
    }

    private var label: LocalizedStringResource { isCopied ? "Copié" : title }

    private func copy() {
        NSPasteboard.general.clearContents()
        guard NSPasteboard.general.setString(text, forType: .string) else { return }
        isCopied = true
        copyCount += 1
    }
}
