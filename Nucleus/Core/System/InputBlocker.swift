import Carbon.HIToolbox
import CoreGraphics
import Foundation

package enum InputBlockerError: DescribedError, Equatable, Sendable {
    case keyboardReserved
    case refused

    package var message: LocalizedStringResource {
        switch self {
        case .keyboardReserved: "Une application réserve le clavier, sans doute pour un mot de passe. Fermez ce champ, puis recommencez."
        case .refused: "macOS a refusé de bloquer le clavier. Vérifiez que Nucleus est autorisé dans Réglages Système > Confidentialité et sécurité > Accessibilité."
        }
    }
}

@MainActor
package final class InputBlocker {
    package static var isKeyboardReserved: Bool { IsSecureEventInputEnabled() }

    private let onKeyboardEvent: (KeyboardEvent) -> Void
    private let onInterruption: () -> Void
    private var tap: CFMachPort?

    package init(onKeyboardEvent: @escaping (KeyboardEvent) -> Void, onInterruption: @escaping () -> Void) {
        self.onKeyboardEvent = onKeyboardEvent
        self.onInterruption = onInterruption
    }

    package func start() throws(InputBlockerError) {
        guard tap == nil else { return }
        guard !Self.isKeyboardReserved else { throw .keyboardReserved }
        let owner = Unmanaged.passRetained(self)
        guard let tap = CGEvent.tapCreate(
            tap: .cghidEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: .max,
            callback: { _, type, event, owner in
                guard let owner else { return Unmanaged.passUnretained(event) }
                let blocker = Unmanaged<InputBlocker>.fromOpaque(owner).takeUnretainedValue()
                let keyboardEvent = KeyboardEvent(type: type, event: event)
                MainActor.assumeIsolated { blocker.receive(type, keyboardEvent) }
                return nil
            },
            userInfo: owner.toOpaque()
        ) else {
            owner.release()
            throw .refused
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, tap, 0), .commonModes)
        self.tap = tap
    }

    package func stop() {
        guard let tap else { return }
        CGEvent.tapEnable(tap: tap, enable: false)
        CFMachPortInvalidate(tap)
        self.tap = nil
        Unmanaged.passUnretained(self).release()
    }

    private func receive(_ type: CGEventType, _ event: KeyboardEvent?) {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            onInterruption()
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
        } else if let event {
            onKeyboardEvent(event)
        }
    }
}
