import CoreGraphics

package struct KeyboardEvent: Sendable {
    package enum Kind: Sendable {
        case pressed
        case released
        case modifiersChanged
    }

    let kind: Kind
    let keyCode: CGKeyCode
    let modifiers: CGEventFlags

    init(kind: Kind, keyCode: CGKeyCode, modifiers: CGEventFlags) {
        self.kind = kind
        self.keyCode = keyCode
        self.modifiers = modifiers
    }

    init?(type: CGEventType, event: CGEvent) {
        switch type {
        case .keyDown: kind = .pressed
        case .keyUp: kind = .released
        case .flagsChanged: kind = .modifiersChanged
        default: return nil
        }
        keyCode = CGKeyCode(event.getIntegerValueField(.keyboardEventKeycode))
        modifiers = event.flags
    }
}

package struct UnlockGesture: Sendable {
    package static let duration: Duration = .seconds(3)

    static let escape: CGKeyCode = 53
    private static let watchedModifiers: CGEventFlags = [.maskCommand, .maskShift, .maskControl, .maskAlternate, .maskSecondaryFn]

    private var heldKeys: Set<CGKeyCode> = []
    private var heldModifiers: CGEventFlags = []
    private var start: ContinuousClock.Instant?

    package init() {}

    package var isHeld: Bool { start != nil }
    package var areKeysReleased: Bool { heldKeys.isEmpty && heldModifiers.isEmpty }

    package func isComplete(at instant: ContinuousClock.Instant = .now) -> Bool {
        start.map { instant - $0 >= Self.duration } ?? false
    }

    package mutating func handle(_ event: KeyboardEvent, at instant: ContinuousClock.Instant = .now) {
        switch event.kind {
        case .pressed: heldKeys.insert(event.keyCode)
        case .released: heldKeys.remove(event.keyCode)
        case .modifiersChanged: break
        }
        heldModifiers = event.modifiers.intersection(Self.watchedModifiers)
        guard !isComplete(at: instant) else { return }
        start = heldKeys == [Self.escape] && heldModifiers == .maskCommand ? start ?? instant : nil
    }
}
