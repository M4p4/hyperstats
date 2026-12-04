// Draws the HyperStats app icon into an .iconset directory. Used by build-app.sh.
import AppKit

let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon.iconset"

func render(_ px: Int) -> Data? {
    guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                                     samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                     colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let s = CGFloat(px)
    let inset = s * 0.09
    let rect = NSRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let shape = NSBezierPath(roundedRect: rect, xRadius: rect.width * 0.225, yRadius: rect.width * 0.225)
    NSGradient(starting: NSColor(red: 0.07, green: 0.13, blue: 0.15, alpha: 1),
               ending: NSColor(red: 0.02, green: 0.05, blue: 0.06, alpha: 1))?.draw(in: shape, angle: -90)

    // An "H" built from two candlesticks joined by a bar. Coordinates are in the unit square of `rect`.
    let mint = NSColor(red: 0.314, green: 0.824, blue: 0.757, alpha: 1)
    func pill(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, radius: CGFloat) -> NSBezierPath {
        NSBezierPath(roundedRect: NSRect(x: rect.minX + rect.width * x, y: rect.minY + rect.height * y,
                                         width: rect.width * w, height: rect.height * h),
                     xRadius: rect.width * radius, yRadius: rect.width * radius)
    }
    mint.setFill()
    let w: CGFloat = 0.15
    // (x, wick low, wick high, body low, body high)
    let candles: [(CGFloat, CGFloat, CGFloat, CGFloat, CGFloat)] = [
        (0.33, 0.17, 0.80, 0.25, 0.70),
        (0.67, 0.20, 0.83, 0.30, 0.75),
    ]
    for (x, lo, hi, bodyLo, bodyHi) in candles {
        pill(x - w * 0.09, lo, w * 0.18, hi - lo, radius: w * 0.09).fill()
        pill(x - w / 2, bodyLo, w, bodyHi - bodyLo, radius: w * 0.22).fill()
    }
    pill(0.33, 0.445, 0.34, 0.11, radius: 0.02).fill()
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])
}

for (name, px) in [("icon_16x16", 16), ("icon_16x16@2x", 32), ("icon_32x32", 32), ("icon_32x32@2x", 64),
                   ("icon_128x128", 128), ("icon_128x128@2x", 256), ("icon_256x256", 256),
                   ("icon_256x256@2x", 512), ("icon_512x512", 512), ("icon_512x512@2x", 1024)] {
    guard let data = render(px) else { exit(1) }
    try data.write(to: URL(fileURLWithPath: out).appendingPathComponent("\(name).png"))
}
