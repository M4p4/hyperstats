// Image helpers for Scripts/make-screenshots.sh, so the README images need nothing but the
// Swift toolchain:
//   readme-images round <in.png> <out.png> <radius>           round the corners
//   readme-images menubar <in.png> <out.png> <points>         draw a menu bar frame into a mock menu bar
//   readme-images gif <out.gif> <width> <hold> <fade> <png>…  crossfading slideshow that loops seamlessly
//   readme-images filmstrip <out.gif> <width> <hold> <step> <group> <png>…  held frame, then quick frames, per group
import AppKit
import ImageIO
import UniformTypeIdentifiers

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("error: \(message)\n".utf8))
    exit(1)
}

func load(_ path: String) -> CGImage {
    guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil),
          let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { fail("cannot read \(path)") }
    return image
}

func canvas(_ width: Int, _ height: Int, draw: (CGContext) -> Void) -> CGImage {
    guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                              space: CGColorSpace(name: CGColorSpace.sRGB)!,
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { fail("cannot create a bitmap") }
    ctx.interpolationQuality = .high
    draw(ctx)
    guard let image = ctx.makeImage() else { fail("cannot create an image") }
    return image
}

func writePNG(_ image: CGImage, _ path: String) {
    guard let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: path) as CFURL, UTType.png.identifier as CFString, 1, nil) else { fail("cannot write \(path)") }
    CGImageDestinationAddImage(dest, image, nil)
    if !CGImageDestinationFinalize(dest) { fail("cannot write \(path)") }
}

let args = Array(CommandLine.arguments.dropFirst())
guard let command = args.first else { fail("usage: readme-images round|menubar|gif|filmstrip …") }

switch command {
case "round":
    guard args.count == 4, let radius = Double(args[3]) else { fail("usage: round <in> <out> <radius>") }
    let image = load(args[1])
    let rect = CGRect(x: 0, y: 0, width: image.width, height: image.height)
    writePNG(canvas(image.width, image.height) { ctx in
        ctx.addPath(CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil))
        ctx.clip()
        ctx.draw(image, in: rect)
    }, args[2])

case "menubar":
    // The frame is the menu bar item on a dark bar (top half) and on a light bar (bottom half),
    // at 4x. Draw the dark one into a mock menu bar, `width` points wide at 2x: app menus on the
    // left, the usual status icons and a clock on the right, HyperStats next to them.
    guard args.count == 4, let points = Double(args[3]) else { fail("usage: menubar <in> <out> <width in points>") }
    let frame = load(args[1])
    // A frame twice as tall as a menu bar holds a dark and a light version; keep the dark one.
    let stacked = frame.height > 150
    guard let item = stacked ? frame.cropping(to: CGRect(x: 0, y: 0, width: frame.width, height: frame.height / 2)) : frame else {
        fail("cannot crop \(args[1])")
    }
    let scale: CGFloat = 2
    let barHeight: CGFloat = 30
    let itemSize = CGSize(width: CGFloat(item.width) / 4, height: CGFloat(item.height) / 4)
    writePNG(canvas(Int(points * scale), Int(barHeight * scale)) { ctx in
        ctx.scaleBy(x: scale, y: scale)
        let bar = CGRect(x: 0, y: 0, width: points, height: barHeight)
        ctx.addPath(CGPath(roundedRect: bar, cornerWidth: 7, cornerHeight: 7, transform: nil))
        ctx.clip()
        ctx.setFillColor(gray: 0.13, alpha: 1)
        ctx.fill(bar)
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        let white = NSColor(white: 1, alpha: 0.92)

        func text(_ string: String, weight: NSFont.Weight) -> NSAttributedString {
            NSAttributedString(string: string, attributes: [.font: NSFont.systemFont(ofSize: 13, weight: weight), .foregroundColor: white])
        }
        func centred(_ string: NSAttributedString, x: CGFloat) {
            string.draw(at: NSPoint(x: x, y: (barHeight - string.size().height) / 2))
        }

        // Left: the frontmost app's menus.
        var x: CGFloat = 16
        for (i, title) in ["Finder", "File", "Edit", "View", "Go", "Window", "Help"].enumerated() {
            let label = text(title, weight: i == 0 ? .bold : .regular)
            centred(label, x: x)
            x += label.size().width + 19
        }

        // Right, from the edge inwards: clock, Control Center, Spotlight, battery, Wi-Fi, then HyperStats.
        var right = points - 14
        let clock = text("Fri 4 Dec  9:41", weight: .medium)
        right -= clock.size().width
        centred(clock, x: right)
        for name in ["switch.2", "magnifyingglass", "battery.75percent", "wifi"] {
            let config = NSImage.SymbolConfiguration(pointSize: name.hasPrefix("battery") ? 17 : 14, weight: .medium)
            guard let symbol = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(config) else { continue }
            let size = symbol.size
            right -= size.width + 15
            let rect = NSRect(x: right, y: (barHeight - size.height) / 2, width: size.width, height: size.height)
            // Template images draw black; tint by filling over the symbol's own alpha.
            let tinted = NSImage(size: size, flipped: false) { r in
                symbol.draw(in: r)
                white.set()
                r.fill(using: .sourceAtop)
                return true
            }
            tinted.draw(in: rect)
        }
        right -= itemSize.width + 9
        if right < x { fail("the menu bar is too narrow for this item") }
        ctx.draw(item, in: CGRect(x: right, y: (barHeight - itemSize.height) / 2, width: itemSize.width, height: itemSize.height))
    }, args[2])

case "gif":
    guard args.count >= 6, let width = Int(args[2]), let hold = Double(args[3]), let fade = Double(args[4]) else {
        fail("usage: gif <out> <width> <hold> <fade> <png>…")
    }
    let sources = args[5...].map(load)
    let height = Int((Double(width) * Double(sources[0].height) / Double(sources[0].width)).rounded())
    let rect = CGRect(x: 0, y: 0, width: width, height: height)
    let scenes = sources.map { image in canvas(width, height) { $0.draw(image, in: rect) } }
    let steps = 3
    let total = scenes.count * (1 + steps)
    guard let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: args[1]) as CFURL, UTType.gif.identifier as CFString, total, nil) else { fail("cannot write \(args[1])") }
    CGImageDestinationSetProperties(dest, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
    func add(_ image: CGImage, seconds: Double) {
        let gif: [CFString: Any] = [kCGImagePropertyGIFDelayTime: seconds, kCGImagePropertyGIFUnclampedDelayTime: seconds]
        CGImageDestinationAddImage(dest, image, [kCGImagePropertyGIFDictionary: gif] as CFDictionary)
    }
    for (i, scene) in scenes.enumerated() {
        add(scene, seconds: hold)
        let next = scenes[(i + 1) % scenes.count]
        for step in 1...steps {
            add(canvas(width, height) { ctx in
                ctx.draw(scene, in: rect)
                ctx.setAlpha(CGFloat(step) / CGFloat(steps + 1))
                ctx.draw(next, in: rect)
            }, seconds: fade / Double(steps))
        }
    }
    if !CGImageDestinationFinalize(dest) { fail("cannot write \(args[1])") }

case "filmstrip":
    // Frames come in groups: the first of each group is held, the rest play quickly. Used for
    // the menu bar item at rest followed by its coin flip to the next market.
    guard args.count >= 7, let width = Int(args[2]), let hold = Double(args[3]), let step = Double(args[4]),
          let group = Int(args[5]), group > 0 else {
        fail("usage: filmstrip <out> <width> <hold> <step> <group size> <png>…")
    }
    let sources = args[6...].map(load)
    let height = Int((Double(width) * Double(sources[0].height) / Double(sources[0].width)).rounded())
    let rect = CGRect(x: 0, y: 0, width: width, height: height)
    guard let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: args[1]) as CFURL, UTType.gif.identifier as CFString, sources.count, nil) else {
        fail("cannot write \(args[1])")
    }
    CGImageDestinationSetProperties(dest, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
    for (i, image) in sources.enumerated() {
        let seconds = i % group == 0 ? hold : step
        let gif: [CFString: Any] = [kCGImagePropertyGIFDelayTime: seconds, kCGImagePropertyGIFUnclampedDelayTime: seconds]
        CGImageDestinationAddImage(dest, canvas(width, height) { $0.draw(image, in: rect) }, [kCGImagePropertyGIFDictionary: gif] as CFDictionary)
    }
    if !CGImageDestinationFinalize(dest) { fail("cannot write \(args[1])") }

default:
    fail("unknown command \(command)")
}
