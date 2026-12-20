// Draws the original Snapline app icon: a sleek midnight-slate squircle
// crossed by a luminous cyan line with two crisp geometric capture cards
// snapped along it.
// Usage: swift scripts/make-icon.swift out.png
import AppKit

let size: CGFloat = 1024
let out = CommandLine.arguments.dropFirst().first ?? "icon.png"

let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil,
    pixelsWide: Int(size),
    pixelsHigh: Int(size),
    bitsPerSample: 8,
    samplesPerPixel: 4,
    hasAlpha: true,
    isPlanar: false,
    colorSpaceName: .deviceRGB,
    bytesPerRow: 0,
    bitsPerPixel: 0
)!

NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let ctx = NSGraphicsContext.current!.cgContext

func rgba(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: r / 255, green: g / 255, blue: b / 255, alpha: a)
}

func dropShadow(_ alpha: CGFloat, blur: CGFloat, y: CGFloat) {
    let s = NSShadow()
    s.shadowColor = rgba(0, 0, 0, alpha)
    s.shadowBlurRadius = blur
    s.shadowOffset = NSSize(width: 0, height: y)
    s.set()
}

// macOS icon grid: 824pt square with 100pt margin.
let body = NSRect(x: 100, y: 100, width: 824, height: 824)
let squircle = NSBezierPath(roundedRect: body, xRadius: 185, yRadius: 185)

ctx.saveGState()
dropShadow(0.36, blur: 28, y: -14)
rgba(16, 24, 39).setFill()
squircle.fill()
ctx.restoreGState()

ctx.saveGState()
squircle.addClip()

// Deep slate-to-teal diagonal gradient.
NSGradient(
    colors: [rgba(15, 23, 42), rgba(17, 45, 78), rgba(12, 74, 110)],
    atLocations: [0, 0.58, 1],
    colorSpace: .sRGB
)!.draw(in: body, angle: -45)

// Soft radial glow behind the snapline.
if let glow = NSGradient(colors: [rgba(56, 189, 248, 0.30), rgba(56, 189, 248, 0)]) {
    glow.draw(
        fromCenter: NSPoint(x: 512, y: 710),
        radius: 0,
        toCenter: NSPoint(x: 512, y: 710),
        radius: 420,
        options: [.drawsAfterEndingLocation]
    )
}

// Subtle horizontal horizon snapline (straight geometric precision).
let lineY: CGFloat = 676
let lineRect = NSRect(x: 120, y: lineY - 7, width: 784, height: 14)
let linePath = NSBezierPath(roundedRect: lineRect, xRadius: 7, yRadius: 7)
ctx.saveGState()
dropShadow(0.45, blur: 18, y: -4)
NSGradient(
    colors: [rgba(125, 211, 252, 0.25), rgba(56, 189, 248, 0.98), rgba(240, 249, 255, 1.0), rgba(56, 189, 248, 0.98), rgba(125, 211, 252, 0.25)],
    atLocations: [0, 0.22, 0.5, 0.78, 1],
    colorSpace: .sRGB
)!.draw(in: linePath, angle: 0)
ctx.restoreGState()

// Helper to draw a sleek snapped card hanging straight from a metallic tab.
func drawCard(centerX: CGFloat, width: CGFloat, height: CGFloat, angle: CGFloat, tabColor: NSColor, drawFace: (NSRect) -> Void) {
    ctx.saveGState()
    ctx.translateBy(x: centerX, y: lineY)
    ctx.rotate(by: angle * .pi / 180)

    let cardRect = NSRect(x: -width / 2, y: -height - 32, width: width, height: height)
    let cardPath = NSBezierPath(roundedRect: cardRect, xRadius: 44, yRadius: 44)

    ctx.saveGState()
    dropShadow(0.45, blur: 40, y: -20)
    rgba(248, 250, 252, 0.96).setFill()
    cardPath.fill()
    ctx.restoreGState()

    ctx.saveGState()
    cardPath.addClip()
    drawFace(cardRect)
    ctx.restoreGState()

    // Crisp glass rim.
    cardPath.lineWidth = 4
    rgba(255, 255, 255, 0.65).setStroke()
    cardPath.stroke()

    // Geometric snap clamp over the line.
    let clamp = NSRect(x: -36, y: -48, width: 72, height: 76)
    let clampPath = NSBezierPath(roundedRect: clamp, xRadius: 20, yRadius: 20)
    ctx.saveGState()
    dropShadow(0.35, blur: 10, y: -4)
    tabColor.setFill()
    clampPath.fill()
    ctx.restoreGState()

    let slot = NSRect(x: -18, y: -6, width: 36, height: 12)
    rgba(15, 23, 42, 0.45).setFill()
    NSBezierPath(roundedRect: slot, xRadius: 6, yRadius: 6).fill()

    ctx.restoreGState()
}

// Back card (left): warm archival note slip with amber snap clamp.
drawCard(centerX: 356, width: 316, height: 392, angle: -4.5, tabColor: rgba(245, 158, 11)) { r in
    rgba(254, 252, 245).setFill()
    r.fill()
    // Top subtle warm band.
    rgba(251, 191, 36).setFill()
    NSRect(x: r.minX, y: r.maxY - 38, width: r.width, height: 38).fill()
    // Geometric note lines.
    rgba(30, 41, 59, 0.85).setFill()
    NSBezierPath(roundedRect: NSRect(x: r.minX + 38, y: r.maxY - 108, width: 170, height: 22), xRadius: 11, yRadius: 11).fill()
    rgba(148, 163, 184, 0.65).setFill()
    for i in 0..<4 {
        let w: CGFloat = [226, 184, 210, 140][i]
        NSBezierPath(roundedRect: NSRect(x: r.minX + 38, y: r.maxY - 162 - CGFloat(i) * 44, width: w, height: 16), xRadius: 8, yRadius: 8).fill()
    }
}

// Front card (right): crisp capture viewfinder card with cyan snap clamp.
drawCard(centerX: 656, width: 344, height: 316, angle: 4.0, tabColor: rgba(56, 189, 248)) { r in
    NSGradient(
        colors: [rgba(14, 165, 233), rgba(37, 99, 235), rgba(30, 58, 138)],
        atLocations: [0, 0.55, 1],
        colorSpace: .sRGB
    )!.draw(in: r, angle: -50)

    // Minimalist geometric snap crosshair / aperture frame.
    let inset = r.insetBy(dx: 54, dy: 52)
    let corner: CGFloat = 46
    let stroke = NSBezierPath()
    stroke.lineWidth = 14
    stroke.lineCapStyle = .round
    stroke.lineJoinStyle = .round
    // Top-left
    stroke.move(to: NSPoint(x: inset.minX, y: inset.maxY - corner))
    stroke.line(to: NSPoint(x: inset.minX, y: inset.maxY))
    stroke.line(to: NSPoint(x: inset.minX + corner, y: inset.maxY))
    // Top-right
    stroke.move(to: NSPoint(x: inset.maxX - corner, y: inset.maxY))
    stroke.line(to: NSPoint(x: inset.maxX, y: inset.maxY))
    stroke.line(to: NSPoint(x: inset.maxX, y: inset.maxY - corner))
    // Bottom-left
    stroke.move(to: NSPoint(x: inset.minX, y: inset.minY + corner))
    stroke.line(to: NSPoint(x: inset.minX, y: inset.minY))
    stroke.line(to: NSPoint(x: inset.minX + corner, y: inset.minY))
    // Bottom-right
    stroke.move(to: NSPoint(x: inset.maxX - corner, y: inset.minY))
    stroke.line(to: NSPoint(x: inset.maxX, y: inset.minY))
    stroke.line(to: NSPoint(x: inset.maxX, y: inset.minY + corner))
    rgba(255, 255, 255, 0.94).setStroke()
    stroke.stroke()

    // Center focus dot.
    rgba(254, 240, 138, 0.96).setFill()
    NSBezierPath(ovalIn: NSRect(x: r.midX - 24, y: r.midY - 24, width: 48, height: 48)).fill()
}

ctx.restoreGState()

// Subtle inner rim highlight.
ctx.saveGState()
squircle.addClip()
squircle.lineWidth = 5
rgba(255, 255, 255, 0.22).setStroke()
squircle.stroke()
ctx.restoreGState()

NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
