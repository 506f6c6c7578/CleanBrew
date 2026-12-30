import AppKit
import FinderSync
import NucleusCore

@objc(FinderExtension)
final class FinderExtension: FIFinderSync {
    private static let application = Bundle.main.bundleURL.appending(path: "../../..").standardizedFileURL
    private static let imageSize = NSSize(width: 18, height: 18)
    private static let imageScales = [1, 2]

    override init() {
        super.init()
        FIFinderSyncController.default().directoryURLs = [URL(filePath: "/")]
    }

    override var toolbarItemName: String { "Nucleus" }

    override var toolbarItemToolTip: String { String(localized: "Compresser, extraire ou préparer les fichiers choisis avec Nucleus") }

    override var toolbarItemImage: NSImage {
        let image = NSImage(size: Self.imageSize)
        for scale in Self.imageScales { Self.representation(scale: scale).map(image.addRepresentation) }
        image.isTemplate = true
        return image
    }

    private static func representation(scale: Int) -> NSBitmapImageRep? {
        guard let symbol = NSImage(systemSymbolName: "atom", accessibilityDescription: nil),
              let representation = NSBitmapImageRep(
                  bitmapDataPlanes: nil, pixelsWide: Int(imageSize.width) * scale, pixelsHigh: Int(imageSize.height) * scale,
                  bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
              )
        else { return nil }
        representation.size = imageSize
        let ratio = min(imageSize.width / symbol.size.width, imageSize.height / symbol.size.height)
        let size = NSSize(width: symbol.size.width * ratio, height: symbol.size.height * ratio)
        let origin = NSPoint(x: (imageSize.width - size.width) / 2, y: (imageSize.height - size.height) / 2)
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: representation)
        symbol.draw(in: NSRect(origin: origin, size: size))
        return representation
    }

    override func menu(for menuKind: FIMenuKind) -> NSMenu? {
        guard menuKind == .toolbarItemMenu else { return nil }
        let files = FIFinderSyncController.default().selectedItemURLs() ?? []
        let menu = NSMenu()
        menu.autoenablesItems = false
        for (index, service) in FinderService.allCases.enumerated() {
            let item = NSMenuItem(title: String(localized: service.title), action: #selector(send), keyEquivalent: "")
            item.image = NSImage(systemSymbolName: service.symbol, accessibilityDescription: nil)
            item.tag = index
            item.isEnabled = service.accepts(files)
            menu.addItem(item)
        }
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: String(localized: "Ouvrir Nucleus"), action: #selector(openNucleus), keyEquivalent: ""))
        return menu
    }

    @objc private func send(_ item: NSMenuItem) {
        guard FinderService.allCases.indices.contains(item.tag) else { return }
        let files = FIFinderSyncController.default().selectedItemURLs() ?? []
        let pasteboard = NSPasteboard.withUniqueName()
        pasteboard.writeObjects(files.map { $0 as NSURL })
        if files.isEmpty || !NSPerformService(FinderService.allCases[item.tag].rawValue, pasteboard) { NSSound.beep() }
        pasteboard.releaseGlobally()
    }

    @objc private func openNucleus(_ item: NSMenuItem) {
        NSWorkspace.shared.openApplication(at: Self.application, configuration: NSWorkspace.OpenConfiguration())
    }
}
