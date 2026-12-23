import AppKit

/// Draws the app icon: the MeoBonsai leaf on its dark surface. Usage: swift make-icon.swift <output.iconset>
let folder = CommandLine.arguments[1]
try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
for (points, scale) in [(16, 1), (16, 2), (32, 1), (32, 2), (128, 1), (128, 2), (256, 1), (256, 2), (512, 1), (512, 2)] {
    let pixels = points * scale
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4,
                                  hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    let size = CGFloat(pixels)
    let tile = NSRect(x: 0, y: 0, width: size, height: size).insetBy(dx: size * 0.09, dy: size * 0.09)
    NSColor(srgbRed: 0.106, green: 0.110, blue: 0.094, alpha: 1).setFill()
    NSBezierPath(roundedRect: tile, xRadius: size * 0.19, yRadius: size * 0.19).fill()
    let lime = NSColor(srgbRed: 0.729, green: 1, blue: 0.161, alpha: 1)
    let ring = NSBezierPath()
    ring.appendArc(withCenter: NSPoint(x: size / 2, y: size / 2), radius: size * 0.27, startAngle: 90, endAngle: 360 + 20)
    ring.lineWidth = size * 0.055
    ring.lineCapStyle = .round
    lime.setStroke()
    ring.stroke()
    let configuration = NSImage.SymbolConfiguration(pointSize: size * 0.24, weight: .semibold).applying(.init(paletteColors: [lime]))
    let leaf = NSImage(systemSymbolName: "leaf.fill", accessibilityDescription: nil)!.withSymbolConfiguration(configuration)!
    leaf.draw(in: NSRect(x: (size - leaf.size.width) / 2, y: (size - leaf.size.height) / 2, width: leaf.size.width, height: leaf.size.height))
    let name = "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"
    try bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: folder + "/" + name))
}
