import SwiftUI

struct ConsoleView: View {
    private static let expandedHeight: CGFloat = 190
    private static let bottomTolerance: CGFloat = 24

    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @Bindable var console: BrewConsole
    @State private var isFollowing = true
    @State private var contentHeight: CGFloat = 0

    var body: some View {
        VStack(spacing: 0) {
            Divider()
            header
            if console.isExpanded {
                Divider()
                output.frame(height: Self.expandedHeight)
            }
        }
        .background(.bar)
    }

    private var header: some View {
        HStack(spacing: 8) {
            Button {
                withAnimation(reducesMotion ? nil : .snappy) { console.isExpanded.toggle() }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .rotationEffect(.degrees(console.isExpanded ? 90 : 0))
                    Text("Console").fontWeight(.medium)
                    if !console.isExpanded, let line = console.lines.last {
                        Text(line.text).font(.caption.monospaced()).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            if console.isRunning {
                ProgressView().controlSize(.small)
                Button("Interrompre", action: console.cancel)
            } else if !console.lines.isEmpty {
                Button("Effacer", action: console.clear)
            }
        }
        .controlSize(.small)
        .frame(height: 22)
        .padding(.horizontal, 16)
        .padding(.vertical, 7)
    }

    private var output: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(console.lines) { line in
                        Text(line.text)
                            .font(.caption.monospaced())
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .scrollView) } action: { frame in
                    if frame.height == contentHeight {
                        isFollowing = frame.maxY <= Self.expandedHeight + Self.bottomTolerance
                    }
                    contentHeight = frame.height
                }
            }
            .onAppear { scrollToEnd(proxy) }
            .onChange(of: console.lines.last?.id) { if isFollowing { scrollToEnd(proxy) } }
        }
    }

    private func scrollToEnd(_ proxy: ScrollViewProxy) {
        if let id = console.lines.last?.id { proxy.scrollTo(id, anchor: .bottom) }
    }
}
