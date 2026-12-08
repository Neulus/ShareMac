// Renders the ShareMac app icon into an .iconset directory.
// Usage: swift scripts/make-icon.swift build/AppIcon.iconset
import AppKit

let out = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)

func render(_ px: Int) -> Data {
    let s = CGFloat(px)
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let inset = s * 0.1
    let body = NSRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let shape = NSBezierPath(roundedRect: body, xRadius: body.width * 0.225, yRadius: body.width * 0.225)
    NSGradient(colors: [NSColor(calibratedRed: 0.20, green: 0.55, blue: 1.0, alpha: 1),
                        NSColor(calibratedRed: 0.45, green: 0.25, blue: 0.95, alpha: 1)])!
        .draw(in: shape, angle: -60)
    // Glass sheen
    NSGraphicsContext.saveGraphicsState()
    shape.addClip()
    NSGradient(colors: [NSColor.white.withAlphaComponent(0.35), NSColor.white.withAlphaComponent(0.0)])!
        .draw(in: NSRect(x: body.minX, y: body.midY, width: body.width, height: body.height / 2), angle: -90)
    NSGraphicsContext.restoreGraphicsState()
    NSColor.white.withAlphaComponent(0.5).setStroke()
    shape.lineWidth = max(1, s * 0.008)
    shape.stroke()

    // Selection corners
    let r = body.insetBy(dx: body.width * 0.2, dy: body.width * 0.2)
    let len = r.width * 0.28
    let corners = NSBezierPath()
    corners.lineWidth = s * 0.045
    corners.lineCapStyle = .round
    corners.lineJoinStyle = .round
    for (x, y, dx, dy) in [(r.minX, r.minY, 1.0, 1.0), (r.maxX, r.minY, -1.0, 1.0),
                           (r.minX, r.maxY, 1.0, -1.0), (r.maxX, r.maxY, -1.0, -1.0)] {
        corners.move(to: NSPoint(x: x + dx * len, y: y))
        corners.line(to: NSPoint(x: x, y: y))
        corners.line(to: NSPoint(x: x, y: y + dy * len))
    }
    NSColor.white.setStroke()
    corners.stroke()

    // Arrow annotation
    let arrow = NSBezierPath()
    arrow.lineWidth = s * 0.04
    arrow.lineCapStyle = .round
    let a = NSPoint(x: r.minX + r.width * 0.3, y: r.minY + r.height * 0.3)
    let b = NSPoint(x: r.maxX - r.width * 0.28, y: r.maxY - r.height * 0.28)
    arrow.move(to: a)
    arrow.line(to: b)
    NSColor(calibratedRed: 1, green: 0.32, blue: 0.3, alpha: 1).setStroke()
    arrow.stroke()
    let head = NSBezierPath()
    let h = s * 0.11
    head.move(to: NSPoint(x: b.x + h * 0.25, y: b.y + h * 0.25))
    head.line(to: NSPoint(x: b.x - h, y: b.y - h * 0.15))
    head.line(to: NSPoint(x: b.x - h * 0.15, y: b.y - h))
    head.close()
    NSColor(calibratedRed: 1, green: 0.32, blue: 0.3, alpha: 1).setFill()
    head.fill()
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

for base in [16, 32, 128, 256, 512] {
    try render(base).write(to: out.appendingPathComponent("icon_\(base)x\(base).png"))
    try render(base * 2).write(to: out.appendingPathComponent("icon_\(base)x\(base)@2x.png"))
}
