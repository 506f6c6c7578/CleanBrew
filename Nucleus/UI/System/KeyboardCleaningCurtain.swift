import AppKit
import NucleusCore
import SwiftUI

@MainActor
final class KeyboardCleaningCurtain {
    private static let fadeDuration: TimeInterval = 0.35

    private var windows: [NSWindow] = []
    private var frames: [NSRect] = []

    func close(over model: KeyboardCleaningModel) {
        let current = NSScreen.screens.map(\.frame)
        guard current != frames else { return }
        if frames.isEmpty { hideCursor() }
        frames = current
        let previous = windows
        windows = current.map { makeWindow(covering: $0, model) }
        fade(windows, to: 1) { previous.forEach { $0.orderOut(nil) } }
    }

    func open() {
        guard !frames.isEmpty else { return }
        let previous = windows
        windows = []
        frames = []
        fade(previous, to: 0) { previous.forEach { $0.orderOut(nil) } }
        showCursor()
    }

    private func makeWindow(covering frame: NSRect, _ model: KeyboardCleaningModel) -> NSWindow {
        let window = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.level = NSWindow.Level(rawValue: Int(CGShieldingWindowLevel()))
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        window.appearance = NSAppearance(named: .darkAqua)
        window.backgroundColor = .black
        window.alphaValue = 0
        window.contentView = NSHostingView(rootView: CurtainContent(model: model))
        window.orderFrontRegardless()
        return window
    }

    private func fade(_ windows: [NSWindow], to opacity: CGFloat, completion: @escaping @MainActor @Sendable () -> Void) {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = Self.fadeDuration
            windows.forEach { $0.animator().alphaValue = opacity }
        } completionHandler: {
            MainActor.assumeIsolated(completion)
        }
    }

    private func hideCursor() {
        CGAssociateMouseAndMouseCursorPosition(0)
        NSCursor.hide()
    }

    private func showCursor() {
        CGAssociateMouseAndMouseCursorPosition(1)
        NSCursor.unhide()
    }
}

private struct CurtainContent: View {
    let model: KeyboardCleaningModel

    var body: some View {
        VStack(spacing: 28) {
            UnlockRing(isUnlocking: model.isUnlocking)
            VStack(spacing: 8) {
                Text("Clavier, trackpad et souris bloqués").font(.title2.weight(.semibold))
                Text("Pour terminer, maintenez ces deux touches pendant \(UnlockGesture.duration.formatted(.units(width: .wide))).")
                    .foregroundStyle(.secondary)
            }
            KeyCaps(keys: ["⌘", "esc"]).scaleEffect(1.6)
            if let endDate = model.endDate {
                Text("Arrêt automatique dans \(Text(timerInterval: .now ... max(.now, endDate), countsDown: true))")
                    .font(.callout)
                    .monospacedDigit()
                    .foregroundStyle(.tertiary)
            }
        }
        .multilineTextAlignment(.center)
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.black)
    }
}

private struct UnlockRing: View {
    private static let lineWidth: CGFloat = 5

    let isUnlocking: Bool

    var body: some View {
        Image(systemName: isUnlocking ? "lock.open" : "keyboard")
            .font(.system(size: 34, weight: .medium))
            .foregroundStyle(.brandSoft)
            .contentTransition(.symbolEffect(.replace))
            .frame(width: 112, height: 112)
            .overlay {
                Circle().stroke(.quaternary, lineWidth: Self.lineWidth)
                Circle()
                    .trim(from: 0, to: isUnlocking ? 1 : 0)
                    .stroke(.brand, style: StrokeStyle(lineWidth: Self.lineWidth, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(isUnlocking ? .linear(duration: UnlockGesture.duration / .seconds(1)) : .easeOut(duration: 0.2), value: isUnlocking)
            }
            .accessibilityHidden(true)
    }
}
