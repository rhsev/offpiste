// Menu bar icon: an arrow that leaves its line, in a ring when off and in a
// filled disc when on.
import AppKit

enum Icon {
    static let off = image(filled: false)
    static let on = image(filled: true)
    static let missing = NSImage(systemSymbolName: "exclamationmark.circle", accessibilityDescription: nil)?
        .withSymbolConfiguration(.init(pointSize: 16, weight: .medium))

    private static func image(filled: Bool) -> NSImage {
        let image = NSImage(size: NSSize(width: 19, height: 19), flipped: false) { rect in
            NSColor.black.set()
            let disc = NSBezierPath(ovalIn: rect.insetBy(dx: filled ? 0.75 : 1.5, dy: filled ? 0.75 : 1.5))
            if filled { disc.fill() } else {
                disc.lineWidth = 1.5
                disc.stroke()
            }
            let arrow = NSBezierPath()
            arrow.move(to: NSPoint(x: 6.6, y: 14.6))
            arrow.line(to: NSPoint(x: 6.6, y: 13.1))
            arrow.curve(to: NSPoint(x: 11.3, y: 7.9), controlPoint1: NSPoint(x: 6.6, y: 10.1),
                        controlPoint2: NSPoint(x: 11.3, y: 10.9))
            arrow.line(to: NSPoint(x: 11.3, y: 4.9))
            arrow.move(to: NSPoint(x: 8.8, y: 7.1))
            arrow.line(to: NSPoint(x: 11.3, y: 4.6))
            arrow.line(to: NSPoint(x: 13.8, y: 7.1))
            arrow.lineWidth = 1.6
            arrow.lineCapStyle = .round
            arrow.lineJoinStyle = .round
            // In the disc the arrow is cut out, so the menu bar shows through.
            if filled { NSGraphicsContext.current?.compositingOperation = .destinationOut }
            arrow.stroke()
            return true
        }
        image.isTemplate = true
        return image
    }
}
