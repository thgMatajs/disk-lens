import SwiftUI

/// The Disk Lens mark: a leaf cut out of a disc. `scripts/make-icon.swift` draws the same leaf in the app icon.
struct BrandMark: Shape {
    func path(in rect: CGRect) -> Path {
        let side = min(rect.width, rect.height)
        let disc = CGRect(x: rect.midX - side / 2, y: rect.midY - side / 2, width: side, height: side)
        let inset = side * 0.24
        var placement = CGAffineTransform(translationX: disc.minX + inset, y: disc.maxY - inset).scaledBy(x: side - 2 * inset, y: 2 * inset - side)
        guard let leaf = Self.leaf.copy(using: &placement) else { return Path(ellipseIn: disc) }
        return Path(CGPath(ellipseIn: disc, transform: nil).subtracting(leaf))
    }

    /// Drawn in a unit square whose origin is the bottom left corner.
    private static let leaf: CGPath = {
        let body = CGMutablePath()
        body.move(to: CGPoint(x: 0.2, y: 0.2))
        body.addCurve(to: CGPoint(x: 0.94, y: 0.94), control1: CGPoint(x: 0.04, y: 0.68), control2: CGPoint(x: 0.44, y: 0.96))
        body.addCurve(to: CGPoint(x: 0.2, y: 0.2), control1: CGPoint(x: 0.96, y: 0.44), control2: CGPoint(x: 0.68, y: 0.04))
        body.closeSubpath()
        let stem = line(from: 0.07, to: 0.3, width: 0.1)
        let vein = line(from: 0.36, to: 0.7, width: 0.06)
        return body.union(stem).subtracting(vein)
    }()

    private static func line(from start: CGFloat, to end: CGFloat, width: CGFloat) -> CGPath {
        let line = CGMutablePath()
        line.move(to: CGPoint(x: start, y: start))
        line.addLine(to: CGPoint(x: end, y: end))
        return line.copy(strokingWithWidth: width, lineCap: .round, lineJoin: .round, miterLimit: 1)
    }
}
