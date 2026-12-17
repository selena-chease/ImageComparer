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

// Rounded macOS icon background
let inset: CGFloat = 68
let bgRect = CGRect(x: inset, y: inset, width: size - inset * 2, height: size - inset * 2)
let bgPath = CGPath(roundedRect: bgRect, cornerWidth: 196, cornerHeight: 196, transform: nil)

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
