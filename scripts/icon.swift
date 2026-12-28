import AppKit

// Use a fixed coordinate system so the iconset is independent of the Mac's display scale.
func drawIcon(pixels: Int) -> NSBitmapImageRep {
    let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
    )!
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    let scale = CGFloat(pixels) / 128
    NSGraphicsContext.current!.cgContext.scaleBy(x: scale, y: scale)

    let tile = NSBezierPath(roundedRect: NSRect(x: 10, y: 10, width: 108, height: 108),
                            xRadius: 25, yRadius: 25)
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowOffset = NSSize(width: 0, height: -2)
    shadow.shadowBlurRadius = 4 * scale
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.28)
    shadow.set()
    NSColor.black.setFill()
    tile.fill()
    NSGraphicsContext.restoreGraphicsState()
    NSGradient(starting: NSColor(srgbRed: 0.13, green: 0.26, blue: 0.43, alpha: 1),
               ending: NSColor(srgbRed: 0.03, green: 0.06, blue: 0.16, alpha: 1))!
        .draw(in: tile, angle: -75)

    let mint = NSColor(srgbRed: 0.34, green: 1, blue: 0.73, alpha: 1)
    let strokeWidth: CGFloat = pixels <= 32 ? 10 : 8
    let context = NSGraphicsContext.current!.cgContext
    context.saveGState()
    context.setLineWidth(strokeWidth)
    context.setLineCap(.round)
    context.move(to: CGPoint(x: 28, y: 34))
    context.addArc(center: CGPoint(x: 64, y: 64), radius: 36,
                   startAngle: .pi, endAngle: 0, clockwise: true)
    context.addLine(to: CGPoint(x: 100, y: 34))
    context.replacePathWithStrokedPath()
    context.clip()
    let cyan = NSColor(srgbRed: 0.15, green: 0.69, blue: 1, alpha: 1)
    NSGradient(starting: cyan, ending: mint)!.draw(in: tile.bounds, angle: 55)
    context.restoreGState()

    let prompt = NSBezierPath()
    prompt.lineWidth = strokeWidth
    prompt.lineCapStyle = .round
    prompt.lineJoinStyle = .round
    prompt.move(to: NSPoint(x: 48, y: 70))
    prompt.line(to: NSPoint(x: 61, y: 58))
    prompt.line(to: NSPoint(x: 48, y: 46))
    NSColor.white.setStroke()
    prompt.stroke()
    let cursor = NSBezierPath()
    cursor.lineWidth = strokeWidth
    cursor.lineCapStyle = .round
    cursor.move(to: NSPoint(x: 68, y: 46))
    cursor.line(to: NSPoint(x: 81, y: 46))
    mint.setStroke()
    cursor.stroke()
    return bitmap
}

let iconset = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let image = drawIcon(pixels: size * scale)
        let suffix = scale == 2 ? "@2x" : ""
        let path = iconset.appendingPathComponent("icon_\(size)x\(size)\(suffix).png")
        try image.representation(using: .png, properties: [:])!.write(to: path)
    }
}
