import AppKit
import CoreImage.CIFilterBuiltins
import SwiftUI

extension View {
    func blursBehindModals() -> some View {
        modifier(ModalBackdrop())
    }
}

private struct ModalBackdrop: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reducesMotion

    func body(content: Content) -> some View {
        content
            .onReceive(NotificationCenter.default.publisher(for: NSWindow.willBeginSheetNotification)) { notification in
                mainWindow(in: notification)?.blur(animated: !reducesMotion)
            }
            .onReceive(NotificationCenter.default.publisher(for: NSWindow.didEndSheetNotification)) { notification in
                mainWindow(in: notification)?.removeBlur()
            }
    }

    private func mainWindow(in notification: Notification) -> NSWindow? {
        (notification.object as? NSWindow).flatMap { $0.isMainApplicationWindow ? $0 : nil }
    }
}

private extension NSWindow {
    private static let blurName = "modalBackdrop"
    private static let blurRadius: Float = 3
    private static let blurDuration: CFTimeInterval = 0.2

    private var layeredViews: [NSView] { contentView?.superview?.subviews ?? [] }

    func blur(animated: Bool) {
        for view in layeredViews {
            let filter = CIFilter.gaussianBlur()
            filter.name = Self.blurName
            filter.radius = Self.blurRadius
            view.wantsLayer = true
            view.layerUsesCoreImageFilters = true
            view.contentFilters = [filter]
            if animated { view.layer?.add(Self.blurAnimation, forKey: Self.blurName) }
        }
    }

    func removeBlur() {
        for view in layeredViews { view.contentFilters = [] }
    }

    private static var blurAnimation: CABasicAnimation {
        let animation = CABasicAnimation(keyPath: "filters.\(blurName).\(kCIInputRadiusKey)")
        animation.fromValue = 0
        animation.toValue = blurRadius
        animation.duration = blurDuration
        return animation
    }
}
