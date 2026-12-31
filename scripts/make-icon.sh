#!/bin/sh
# Renders icons/offpiste.svg to icons/offpiste.icns. Run it after changing the drawing.
set -e
cd "$(dirname "$0")/.."
SET="$(mktemp -d)/offpiste.iconset"
mkdir "$SET"
swift - "$SET" <<'SWIFT'
import AppKit
let image = NSImage(contentsOfFile: "icons/offpiste.svg")!
for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = points * scale
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
                                   samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                   colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSGraphicsContext.current!.imageInterpolation = .high
        image.draw(in: NSRect(x: 0, y: 0, width: pixels, height: pixels))
        let name = "icon_\(points)x\(points)" + (scale == 2 ? "@2x" : "") + ".png"
        try! rep.representation(using: .png, properties: [:])!
            .write(to: URL(fileURLWithPath: CommandLine.arguments[1] + "/" + name))
    }
}
SWIFT
iconutil -c icns "$SET" -o icons/offpiste.icns
rm -r "$(dirname "$SET")"
echo "wrote icons/offpiste.icns"
