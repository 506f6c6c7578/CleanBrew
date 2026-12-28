import CoreGraphics
@testable import NucleusCore
import Testing

@Suite struct UnlockGestureTests {
    private static let otherKey: CGKeyCode = 0
    private let start = ContinuousClock.now
    private var end: ContinuousClock.Instant { start + UnlockGesture.duration }

    private func gesture(_ events: [(KeyboardEvent.Kind, CGKeyCode, CGEventFlags)]) -> UnlockGesture {
        events.reduce(into: UnlockGesture()) { gesture, event in
            gesture.handle(KeyboardEvent(kind: event.0, keyCode: event.1, modifiers: event.2), at: start)
        }
    }

    @Test func unlocksAfterHoldingBothKeys() {
        let gesture = gesture([(.modifiersChanged, 55, .maskCommand), (.pressed, UnlockGesture.escape, .maskCommand)])
        #expect(gesture.isHeld)
        #expect(!gesture.isComplete(at: start + .seconds(2)))
        #expect(gesture.isComplete(at: end))
        #expect(!gesture.areKeysReleased)
    }

    @Test func keepsItsStartWhileTheKeyRepeats() {
        var gesture = gesture([(.pressed, UnlockGesture.escape, [.maskCommand, .maskAlphaShift])])
        gesture.handle(KeyboardEvent(kind: .pressed, keyCode: UnlockGesture.escape, modifiers: .maskCommand), at: start + .seconds(2))
        #expect(gesture.isComplete(at: end))
    }

    @Test(arguments: [CGEventFlags.maskShift, .maskControl, .maskAlternate, .maskSecondaryFn])
    func ignoresOtherModifiers(modifier: CGEventFlags) {
        #expect(!gesture([(.pressed, UnlockGesture.escape, modifier)]).isHeld)
        #expect(!gesture([(.pressed, UnlockGesture.escape, [.maskCommand, modifier])]).isHeld)
    }

    @Test func startsAgainAfterAnotherKey() {
        var gesture = gesture([(.pressed, UnlockGesture.escape, .maskCommand), (.pressed, Self.otherKey, .maskCommand)])
        #expect(!gesture.isComplete(at: end))
        gesture.handle(KeyboardEvent(kind: .released, keyCode: Self.otherKey, modifiers: .maskCommand), at: end)
        #expect(gesture.isHeld)
        #expect(!gesture.isComplete(at: end))
        #expect(gesture.isComplete(at: end + UnlockGesture.duration))
    }

    @Test func staysUnlockedOnceComplete() {
        var gesture = gesture([(.pressed, UnlockGesture.escape, .maskCommand)])
        gesture.handle(KeyboardEvent(kind: .released, keyCode: UnlockGesture.escape, modifiers: []), at: end)
        #expect(gesture.isComplete(at: end))
        #expect(gesture.areKeysReleased)
    }

    @Test func stopsWhenAKeyIsReleased() {
        let held: [(KeyboardEvent.Kind, CGKeyCode, CGEventFlags)] = [(.pressed, UnlockGesture.escape, .maskCommand)]
        #expect(!gesture(held + [(.modifiersChanged, 55, [])]).isHeld)
        #expect(!gesture(held + [(.released, UnlockGesture.escape, .maskCommand)]).isHeld)
        #expect(gesture(held + [(.released, UnlockGesture.escape, .maskCommand), (.modifiersChanged, 55, [])]).areKeysReleased)
    }
}
