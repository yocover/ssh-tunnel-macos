import AppKit
import CoreText

enum StatusArtwork {
    private static let titleX: CGFloat = 16
    private static let height: CGFloat = 20
    private static let title = text("SSH", font: .menuBarFont(ofSize: 0))
    private static let speedFont = NSFont.monospacedDigitSystemFont(ofSize: 9, weight: .medium)
    private static let compactWidth = titleX + ceil(CTLineGetBoundsWithOptions(title, .useGlyphPathBounds).width) + 2
    private static let speedX = compactWidth + 6

    static func image(available: Bool, showsSpeed: Bool, rates: TunnelRates?) -> NSImage {
        let download = showsSpeed ? text("↓ \(rates?.download ?? "—")", font: speedFont) : nil
        let upload = showsSpeed ? text("↑ \(rates?.upload ?? "—")", font: speedFont) : nil
        let size = NSSize(width: showsSpeed ? speedX + 58 : compactWidth, height: height)
        let image = NSImage(size: size, flipped: false) { rect in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            if !available {
                drawArrow(in: context, centerY: rect.midY, up: false, color: .black)
            }
            draw(title, in: context, x: titleX, centerY: rect.midY)
            if let download, let upload {
                draw(download, in: context, x: speedX, centerY: rect.midY + 4.5)
                draw(upload, in: context, x: speedX, centerY: rect.midY - 4.5)
            }
            return true
        }
        image.isTemplate = true
        return image
    }

    // The green arrow is drawn separately so AppKit can tint the rest for the menu-bar background.
    static let greenArrow = NSImage(size: NSSize(width: 12, height: height), flipped: false) { rect in
        guard let context = NSGraphicsContext.current?.cgContext else { return false }
        drawArrow(in: context, centerY: rect.midY, up: true,
                  color: NSColor(srgbRed: 51 / 255, green: 199 / 255, blue: 89 / 255, alpha: 1))
        return true
    }

    private static func text(_ value: String, font: NSFont) -> CTLine {
        CTLineCreateWithAttributedString(NSAttributedString(string: value, attributes: [
            .font: font, .foregroundColor: NSColor.black
        ]))
    }

    private static func draw(_ line: CTLine, in context: CGContext, x: CGFloat, centerY: CGFloat) {
        let bounds = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        context.textMatrix = .identity
        context.textPosition = CGPoint(x: x - bounds.minX, y: centerY - bounds.midY)
        CTLineDraw(line, context)
    }

    private static func drawArrow(in context: CGContext, centerY: CGFloat, up: Bool, color: NSColor) {
        let tip = centerY + (up ? 5 : -5)
        let tail = centerY + (up ? -5 : 5)
        let shoulder = tip + (up ? -3.5 : 3.5)
        context.saveGState()
        defer { context.restoreGState() }
        context.setStrokeColor(color.cgColor)
        context.setLineWidth(1.6)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        context.move(to: CGPoint(x: 6, y: tail))
        context.addLine(to: CGPoint(x: 6, y: tip))
        context.move(to: CGPoint(x: 2.5, y: shoulder))
        context.addLine(to: CGPoint(x: 6, y: tip))
        context.addLine(to: CGPoint(x: 9.5, y: shoulder))
        context.strokePath()
    }
}

final class StatusArrowView: NSImageView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
