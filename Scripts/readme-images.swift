// Image helpers for Scripts/make-screenshots.sh, so the README images need nothing but the
// Swift toolchain:
//   readme-images round <in.png> <out.png> <radius>           round the corners
//   readme-images strip <in.png> <out.png> <width>            centre a menu bar frame on a dark bar of that width
//   readme-images gif <out.gif> <width> <hold> <fade> <png>…  crossfading slideshow that loops seamlessly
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
guard let command = args.first else { fail("usage: readme-images round|strip|gif …") }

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

case "strip":
    // The frame is the menu bar item on a dark bar (top half) and on a light bar (bottom half).
    // Keep the dark one, centred on a bar of the given width with a little room above and below.
    guard args.count == 4, let width = Int(args[3]) else { fail("usage: strip <in> <out> <width>") }
    let image = load(args[1])
    let half = image.height / 2
    guard width >= image.width,
          let dark = image.cropping(to: CGRect(x: 0, y: 0, width: image.width, height: half)) else { fail("frame is wider than the strip") }
    let margin = half / 4
    writePNG(canvas(width, half + margin * 2) { ctx in
        ctx.setFillColor(gray: 0.13, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: half + margin * 2))
        ctx.draw(dark, in: CGRect(x: CGFloat(width - image.width) / 2, y: CGFloat(margin), width: CGFloat(image.width), height: CGFloat(half)))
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

default:
    fail("unknown command \(command)")
}
