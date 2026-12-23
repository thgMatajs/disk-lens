import AppKit

/// Draws the app icon: the leaf of `BrandMark.swift` inside a usage ring, on the dark surface of MeoBonsai.
/// Usage: swift scripts/make-icon.swift AppIcon.iconset && iconutil -c icns AppIcon.iconset -o Support/AppIcon.icns
func leafPath() -> CGPath {
    let body = CGMutablePath()
    body.move(to: CGPoint(x: 0.2, y: 0.2))
    body.addCurve(to: CGPoint(x: 0.94, y: 0.94), control1: CGPoint(x: 0.04, y: 0.68), control2: CGPoint(x: 0.44, y: 0.96))
    body.addCurve(to: CGPoint(x: 0.2, y: 0.2), control1: CGPoint(x: 0.96, y: 0.44), control2: CGPoint(x: 0.68, y: 0.04))
    body.closeSubpath()
    let stem = line(from: 0.07, to: 0.3, width: 0.1)
    let vein = line(from: 0.36, to: 0.7, width: 0.06)
    return body.union(stem).subtracting(vein)
}

func line(from start: CGFloat, to end: CGFloat, width: CGFloat) -> CGPath {
    let line = CGMutablePath()
    line.move(to: CGPoint(x: start, y: start))
    line.addLine(to: CGPoint(x: end, y: end))
    return line.copy(strokingWithWidth: width, lineCap: .round, lineJoin: .round, miterLimit: 1)
}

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
    let leafSide = size * 0.3
    var placement = CGAffineTransform(translationX: (size - leafSide) / 2, y: (size - leafSide) / 2).scaledBy(x: leafSide, y: leafSide)
    let context = NSGraphicsContext.current!.cgContext
    context.addPath(leafPath().copy(using: &placement)!)
    context.setFillColor(lime.cgColor)
    context.fillPath()
    let name = "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"
    try bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: folder + "/" + name))
}
