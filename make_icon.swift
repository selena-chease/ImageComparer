import AppKit
import CoreGraphics

let args = CommandLine.arguments
guard args.count >= 2 else {
    fputs("Usage: make_icon.swift <output_png_path>\n", stderr)
    exit(1)
}
let outPath = args[1]

let size: CGFloat = 1024
let colorSpace = CGColorSpaceCreateDeviceRGB()
guard let ctx = CGContext(
    data: nil,
    width: Int(size),
    height: Int(size),
    bitsPerComponent: 8,
    bytesPerRow: 0,
    space: colorSpace,
    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
) else {
    exit(1)
}

// Standard macOS (Big Sur+) app icon grid:
// 1024×1024 canvas, 824×824 icon body centered (100px margin), ~185.4px continuous-corner squircle.
let inset: CGFloat = 100
let bodySize = size - inset * 2 // 824
let cornerRadius: CGFloat = 185.4
let bgRect = CGRect(x: inset, y: inset, width: bodySize, height: bodySize)

/// Apple-style continuous ("squircle") rounded rectangle.
func continuousRoundedRect(_ rect: CGRect, radius r: CGFloat) -> CGPath {
    let path = CGMutablePath()
    // Each corner: C = corner point, a = unit vector back along the incoming edge, b = along the outgoing edge.
    // Offsets are (along a, along b) in units of r.
    func pt(_ c: CGPoint, _ a: CGVector, _ b: CGVector, _ p: CGFloat, _ q: CGFloat) -> CGPoint {
        CGPoint(x: c.x + (a.dx * p + b.dx * q) * r, y: c.y + (a.dy * p + b.dy * q) * r)
    }
    func corner(_ c: CGPoint, _ a: CGVector, _ b: CGVector, first: Bool) {
        let start = pt(c, a, b, 1.52866483, 0)
        if first { path.move(to: start) } else { path.addLine(to: start) }
        path.addCurve(to: pt(c, a, b, 0.66993427, 0.06549600),
                      control1: pt(c, a, b, 1.08849323, 0),
                      control2: pt(c, a, b, 0.86840689, 0))
        path.addLine(to: pt(c, a, b, 0.63149399, 0.07491100))
        path.addCurve(to: pt(c, a, b, 0.07491100, 0.63149399),
                      control1: pt(c, a, b, 0.37282392, 0.16905899),
                      control2: pt(c, a, b, 0.16905899, 0.37282392))
        path.addLine(to: pt(c, a, b, 0.06549600, 0.66993427))
        path.addCurve(to: pt(c, a, b, 0, 1.52866483),
                      control1: pt(c, a, b, 0, 0.86840689),
                      control2: pt(c, a, b, 0, 1.08849323))
    }
    corner(CGPoint(x: rect.maxX, y: rect.maxY), CGVector(dx: -1, dy: 0), CGVector(dx: 0, dy: -1), first: true)
    corner(CGPoint(x: rect.maxX, y: rect.minY), CGVector(dx: 0, dy: 1), CGVector(dx: -1, dy: 0), first: false)
    corner(CGPoint(x: rect.minX, y: rect.minY), CGVector(dx: 1, dy: 0), CGVector(dx: 0, dy: 1), first: false)
    corner(CGPoint(x: rect.minX, y: rect.maxY), CGVector(dx: 0, dy: -1), CGVector(dx: 1, dy: 0), first: false)
    path.closeSubpath()
    return path
}

let bgPath = continuousRoundedRect(bgRect, radius: cornerRadius)

// Standard soft drop shadow beneath the icon body
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 20, color: CGColor(red: 0, green: 0, blue: 0, alpha: 0.30))
ctx.setFillColor(CGColor(red: 0.06, green: 0.13, blue: 0.22, alpha: 1.0))
ctx.addPath(bgPath)
ctx.fillPath()
ctx.restoreGState()

ctx.saveGState()
ctx.addPath(bgPath)
ctx.clip()

// Deep slate-navy to lagoon-teal gradient
let colors = [
    CGColor(red: 0.06, green: 0.13, blue: 0.22, alpha: 1.0),
    CGColor(red: 0.10, green: 0.26, blue: 0.34, alpha: 1.0),
    CGColor(red: 0.13, green: 0.45, blue: 0.44, alpha: 1.0)
] as CFArray
if let grad = CGGradient(colorsSpace: colorSpace, colors: colors, locations: [0.0, 0.55, 1.0]) {
    ctx.drawLinearGradient(
        grad,
        start: CGPoint(x: bgRect.minX, y: bgRect.maxY),
        end: CGPoint(x: bgRect.maxX, y: bgRect.minY),
        options: []
    )
}

// Artwork below was designed for an 888px body; scale it about the center to fit the 824px body.
let artScale = bodySize / 888.0
ctx.translateBy(x: size / 2, y: size / 2)
ctx.scaleBy(x: artScale, y: artScale)
ctx.translateBy(x: -size / 2, y: -size / 2)

// Subtle left/right pane rectangles
let cardInsetX: CGFloat = 160
let cardInsetY: CGFloat = 225
let gap: CGFloat = 26
let cardW = (size - cardInsetX * 2 - gap) / 2
let cardH = size - cardInsetY * 2

let leftCard = CGRect(x: cardInsetX, y: cardInsetY, width: cardW, height: cardH)
let rightCard = CGRect(x: cardInsetX + cardW + gap, y: cardInsetY, width: cardW, height: cardH)

let leftPath = CGPath(roundedRect: leftCard, cornerWidth: 44, cornerHeight: 44, transform: nil)
ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.14))
ctx.addPath(leftPath)
ctx.fillPath()
ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.32))
ctx.setLineWidth(6)
ctx.addPath(leftPath)
ctx.strokePath()

let rightPath = CGPath(roundedRect: rightCard, cornerWidth: 44, cornerHeight: 44, transform: nil)
ctx.setFillColor(CGColor(red: 0.22, green: 0.80, blue: 0.75, alpha: 0.24))
ctx.addPath(rightPath)
ctx.fillPath()
ctx.setStrokeColor(CGColor(red: 0.50, green: 0.96, blue: 0.90, alpha: 0.85))
ctx.setLineWidth(8)
ctx.addPath(rightPath)
ctx.strokePath()

// Simple stylized mountain & sun silhouette across both panes (sharper/brighter on right)
func drawScene(in rect: CGRect, bright: Bool) {
    ctx.saveGState()
    let clipPath = CGPath(roundedRect: rect.insetBy(dx: 8, dy: 8), cornerWidth: 36, cornerHeight: 36, transform: nil)
    ctx.addPath(clipPath)
    ctx.clip()

    // Sun
    let sunAlpha: CGFloat = bright ? 0.95 : 0.45
    ctx.setFillColor(CGColor(red: 0.99, green: 0.85, blue: 0.45, alpha: sunAlpha))
    let sunR: CGFloat = 46
    ctx.fillEllipse(in: CGRect(x: rect.midX - sunR, y: rect.maxY - 190, width: sunR * 2, height: sunR * 2))

    // Mountain ridge
    let ridge = CGMutablePath()
    ridge.move(to: CGPoint(x: rect.minX, y: rect.minY))
    ridge.addLine(to: CGPoint(x: rect.minX, y: rect.minY + 185))
    ridge.addLine(to: CGPoint(x: rect.minX + rect.width * 0.42, y: rect.minY + 320))
    ridge.addLine(to: CGPoint(x: rect.minX + rect.width * 0.72, y: rect.minY + 235))
    ridge.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + 290))
    ridge.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
    ridge.closeSubpath()

    ctx.setFillColor(bright
        ? CGColor(red: 0.14, green: 0.76, blue: 0.70, alpha: 0.78)
        : CGColor(red: 0.75, green: 0.82, blue: 0.88, alpha: 0.35))
    ctx.addPath(ridge)
    ctx.fillPath()
    ctx.restoreGState()
}

drawScene(in: leftCard, bright: false)
drawScene(in: rightCard, bright: true)

// Center divider line + circular handle
ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.95))
ctx.setLineWidth(10)
ctx.move(to: CGPoint(x: size / 2, y: cardInsetY - 40))
ctx.addLine(to: CGPoint(x: size / 2, y: size - cardInsetY + 40))
ctx.strokePath()

let handleR: CGFloat = 54
ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
ctx.fillEllipse(in: CGRect(x: size / 2 - handleR, y: size / 2 - handleR, width: handleR * 2, height: handleR * 2))

// Left/right chevron arrows inside handle
ctx.setStrokeColor(CGColor(red: 0.08, green: 0.20, blue: 0.28, alpha: 1))
ctx.setLineWidth(10)
ctx.setLineCap(.round)
ctx.setLineJoin(.round)
// Left arrow
ctx.move(to: CGPoint(x: size / 2 - 12, y: size / 2 + 18))
ctx.addLine(to: CGPoint(x: size / 2 - 30, y: size / 2))
ctx.addLine(to: CGPoint(x: size / 2 - 12, y: size / 2 - 18))
// Right arrow
ctx.move(to: CGPoint(x: size / 2 + 12, y: size / 2 + 18))
ctx.addLine(to: CGPoint(x: size / 2 + 30, y: size / 2))
ctx.addLine(to: CGPoint(x: size / 2 + 12, y: size / 2 - 18))
ctx.strokePath()

ctx.restoreGState()

// Subtle outer border highlight
ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.20))
ctx.setLineWidth(4)
ctx.addPath(bgPath)
ctx.strokePath()

guard let cgImage = ctx.makeImage() else { exit(1) }
let rep = NSBitmapImageRep(cgImage: cgImage)
guard let data = rep.representation(using: .png, properties: [:]) else { exit(1) }
try data.write(to: URL(fileURLWithPath: outPath))
