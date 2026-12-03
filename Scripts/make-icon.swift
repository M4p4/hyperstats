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

    // Candles
    let mint = NSColor(red: 0.314, green: 0.824, blue: 0.757, alpha: 1)
    let red = NSColor(red: 0.94, green: 0.39, blue: 0.48, alpha: 1)
    // (x, low, high, open, close) in unit coordinates of `rect`
    let candles: [(CGFloat, CGFloat, CGFloat, CGFloat, CGFloat)] = [
        (0.24, 0.24, 0.50, 0.30, 0.44),
        (0.41, 0.30, 0.56, 0.50, 0.36),
        (0.58, 0.32, 0.70, 0.38, 0.62),
        (0.75, 0.50, 0.80, 0.56, 0.74),
    ]
    let w = rect.width * 0.105
    for (x, lo, hi, o, c) in candles {
        let color = c >= o ? mint : red
        color.setFill()
        let cx = rect.minX + rect.width * x
        NSBezierPath(roundedRect: NSRect(x: cx - w * 0.09, y: rect.minY + rect.height * lo, width: w * 0.18, height: rect.height * (hi - lo)),
                     xRadius: w * 0.09, yRadius: w * 0.09).fill()
        NSBezierPath(roundedRect: NSRect(x: cx - w / 2, y: rect.minY + rect.height * min(o, c), width: w, height: rect.height * abs(c - o)),
                     xRadius: w * 0.22, yRadius: w * 0.22).fill()
    }
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])
}

for (name, px) in [("icon_16x16", 16), ("icon_16x16@2x", 32), ("icon_32x32", 32), ("icon_32x32@2x", 64),
                   ("icon_128x128", 128), ("icon_128x128@2x", 256), ("icon_256x256", 256),
                   ("icon_256x256@2x", 512), ("icon_512x512", 512), ("icon_512x512@2x", 1024)] {
    guard let data = render(px) else { exit(1) }
    try data.write(to: URL(fileURLWithPath: out).appendingPathComponent("\(name).png"))
}
