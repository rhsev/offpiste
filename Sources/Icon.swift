// Menu bar icon: the snowboarder of the app icon, simplified for the size. Alone
// when off, cut out of a filled shape when on.
import AppKit

enum Icon {
    static let off = image(filled: false)
    static let on = image(filled: true)
    static let missing = NSImage(systemSymbolName: "exclamationmark.circle", accessibilityDescription: nil)?
        .withSymbolConfiguration(.init(pointSize: 16, weight: .medium))

    /// Coordinates of icons/offpiste.svg, with y pointing down.
    private static let limbs: [(points: [(CGFloat, CGFloat)], width: CGFloat)] = [
        ([(392, 590), (346, 500), (470, 460)], 72),  // legs
        ([(606, 640), (630, 520), (470, 460)], 72),
        ([(474, 456), (606, 352)], 96),  // body
        ([(600, 346), (446, 296), (316, 322)], 60),  // arms
        ([(616, 358), (716, 456), (826, 436)], 60),
    ]

    private static func image(filled: Bool) -> NSImage {
        let image = NSImage(size: NSSize(width: 24, height: 19), flipped: false) { rect in
            NSColor.black.set()
            if filled {
                NSBezierPath(roundedRect: rect.insetBy(dx: 0.5, dy: 0.5), xRadius: 4.5, yRadius: 4.5).fill()
                // The rider is cut out, so the menu bar shows through.
                NSGraphicsContext.current?.compositingOperation = .destinationOut
            }
            drawRider(in: filled ? rect.insetBy(dx: 2.5, dy: 2) : rect.insetBy(dx: 1, dy: 0.5))
            return true
        }
        image.isTemplate = true
        return image
    }

    private static func drawRider(in rect: NSRect) {
        let box = NSRect(x: 190, y: 215, width: 650, height: 570)
        let scale = min(rect.width / box.width, rect.height / box.height)
        func at(_ x: CGFloat, _ y: CGFloat) -> NSPoint {
            NSPoint(x: rect.midX + (x - box.midX) * scale, y: rect.midY - (y - box.midY) * scale)
        }
        func stroke(_ path: NSBezierPath, _ width: CGFloat) {
            path.lineWidth = width * scale
            path.lineCapStyle = .round
            path.lineJoinStyle = .round
            path.stroke()
        }
        for limb in limbs {
            let path = NSBezierPath()
            path.move(to: at(limb.points[0].0, limb.points[0].1))
            for point in limb.points.dropFirst() { path.line(to: at(point.0, point.1)) }
            stroke(path, limb.width)
        }
        let board = NSBezierPath()
        board.move(to: at(216, 612))
        board.curve(to: at(296, 668), controlPoint1: at(236, 641), controlPoint2: at(263, 660))
        board.line(to: at(712, 772))
        board.curve(to: at(802, 750), controlPoint1: at(747, 779), controlPoint2: at(777, 771))
        stroke(board, 56)
        let head = at(712, 276), radius = 68 * scale
        NSBezierPath(ovalIn: NSRect(x: head.x - radius, y: head.y - radius, width: 2 * radius, height: 2 * radius)).fill()
    }
}
