import AppKit

let output = URL(filePath: CommandLine.arguments[1])
let iconset = FileManager.default.temporaryDirectory.appending(path: "Nucleus-\(UUID().uuidString).iconset")
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: iconset) }

func color(_ value: UInt32) -> NSColor {
    func component(_ shift: UInt32) -> CGFloat { CGFloat(value >> shift & 0xFF) / 255 }
    return NSColor(srgbRed: component(16), green: component(8), blue: component(0), alpha: 1)
}

func fillCircle(center: NSPoint, radius: CGFloat) {
    NSBezierPath(ovalIn: NSRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)).fill()
}

func render(pixels: Int) throws -> Data {
    let side = CGFloat(pixels)
    guard let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
    ) else { throw CocoaError(.fileWriteUnknown) }
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)

    let frame = NSRect(x: side * 0.1, y: side * 0.1, width: side * 0.8, height: side * 0.8)
    let shape = NSBezierPath(roundedRect: frame, xRadius: side * 0.18, yRadius: side * 0.18)
    NSGradient(starting: color(0x8B5CF6), ending: color(0x4C1D95))?.draw(in: shape, angle: -90)

    let center = NSPoint(x: side / 2, y: side / 2)
    let orbit = NSSize(width: side * 0.6, height: side * 0.25)
    let tilt = CGFloat.pi / 4
    NSColor.white.setStroke()
    NSColor.white.setFill()
    for angle in [tilt, -tilt] {
        let path = NSBezierPath(ovalIn: NSRect(x: -orbit.width / 2, y: -orbit.height / 2, width: orbit.width, height: orbit.height))
        path.transform(using: AffineTransform(rotationByRadians: angle))
        path.transform(using: AffineTransform(translationByX: center.x, byY: center.y))
        path.lineWidth = side * 0.034
        path.stroke()
    }
    let electron = orbit.width / 2 * cos(tilt)
    fillCircle(center: NSPoint(x: center.x + electron, y: center.y + electron), radius: side * 0.055)
    fillCircle(center: center, radius: side * 0.09)
    guard let data = bitmap.representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
    return data
}

for points in [16, 32, 128, 256, 512] {
    try render(pixels: points).write(to: iconset.appending(path: "icon_\(points)x\(points).png"))
    try render(pixels: points * 2).write(to: iconset.appending(path: "icon_\(points)x\(points)@2x.png"))
}
let process = try Process.run(URL(filePath: "/usr/bin/iconutil"), arguments: ["-c", "icns", iconset.path, "-o", output.path])
process.waitUntilExit()
exit(process.terminationStatus)
