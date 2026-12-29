import AppKit
@testable import Nucleus
import SwiftUI

@MainActor
struct AccessibleElement {
    private static let controls: Set<NSAccessibility.Role> = [
        .button, .checkBox, .disclosureTriangle, .menuButton, .popUpButton, .radioButton, .slider, .textArea, .textField,
    ]
    private static let scrollerParts: Set<NSAccessibility.Subrole> = [.decrementArrow, .decrementPage, .incrementArrow, .incrementPage]
    private static let legacyReader = NSSelectorFromString("accessibilityAttributeValue:")
    private static let legacyWriter = NSSelectorFromString("accessibilitySetValue:forAttribute:")

    let role: NSAccessibility.Role
    let subrole: NSAccessibility.Subrole
    let name: String

    var isControl: Bool { Self.controls.contains(role) && !Self.scrollerParts.contains(subrole) }

    static func all(in view: some View) -> [AccessibleElement] {
        NSApplication.shared.perform(legacyWriter, with: NSNumber(value: true), with: "AXEnhancedUserInterface")
        let host = NSHostingView(rootView: view)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1100, height: 1400), styleMask: .titled, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        defer { window.close() }
        host.layoutSubtreeIfNeeded()
        return elements(in: host)
    }

    private static func elements(in root: Any) -> [AccessibleElement] {
        guard let object = root as? NSObject else { return [] }
        let children: [Any] = read("Children", of: object) ?? []
        return [AccessibleElement(object)] + children.flatMap(elements)
    }

    private init(_ object: NSObject) {
        role = NSAccessibility.Role(rawValue: Self.read("Role", of: object) ?? "")
        subrole = NSAccessibility.Subrole(rawValue: Self.read("Subrole", of: object) ?? "")
        let title: NSObject? = Self.read("TitleUIElement", of: object)
        let names = ["Label", "Title", "PlaceholderValue"].map { Self.text($0, of: object) }
            + ["Label", "Value"].map { key in title.map { Self.text(key, of: $0) } ?? "" }
        name = names.first { !$0.isEmpty } ?? ""
    }

    private static func text(_ attribute: String, of object: NSObject) -> String {
        read(attribute, of: object) ?? (read(attribute, of: object) as NSAttributedString?)?.string ?? ""
    }

    private static func read<Value>(_ attribute: String, of object: NSObject) -> Value? {
        let key = "accessibility" + attribute
        if object.responds(to: Selector(key)) { return object.value(forKey: key) as? Value }
        guard object.responds(to: legacyReader) else { return nil }
        return object.perform(legacyReader, with: "AX" + attribute)?.takeUnretainedValue() as? Value
    }
}
