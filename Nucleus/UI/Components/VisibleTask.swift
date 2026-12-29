import AppKit
import SwiftUI

extension View {
    func taskWhileVisible(id: some Hashable = 0, _ action: @escaping @MainActor () async -> Void) -> some View {
        modifier(VisibleTask(id: id, action: action))
    }
}

private struct VisibleTask<ID: Hashable>: ViewModifier {
    private struct Trigger: Hashable {
        let id: ID
        let isVisible: Bool
    }

    @State private var isVisible = false
    let id: ID
    let action: @MainActor () async -> Void

    func body(content: Content) -> some View {
        content
            .background { WindowVisibilityReader(isVisible: $isVisible) }
            .task(id: Trigger(id: id, isVisible: isVisible)) { if isVisible { await action() } }
    }
}

private struct WindowVisibilityReader: NSViewRepresentable {
    final class ReaderView: NSView {
        var onChange: (@MainActor (Bool) -> Void)?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            NotificationCenter.default.removeObserver(self)
            if let window {
                NotificationCenter.default.addObserver(
                    self, selector: #selector(readVisibility), name: NSWindow.didChangeOcclusionStateNotification, object: window
                )
            }
            readVisibility()
        }

        @objc private func readVisibility() {
            let isVisible = window?.occlusionState.contains(.visible) == true
            Task { [weak self] in self?.onChange?(isVisible) }
        }
    }

    @Binding var isVisible: Bool

    func makeNSView(context: Context) -> ReaderView {
        let view = ReaderView()
        view.onChange = { if isVisible != $0 { isVisible = $0 } }
        return view
    }

    func updateNSView(_ view: ReaderView, context: Context) {}
}
