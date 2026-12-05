import AppKit

/// What the menu bar item shows at one moment.
struct BarFace {
    /// The coin, or nil while its icon has not loaded.
    var icon: NSImage?
    /// The lines of text on their own.
    var text: NSImage
    /// Icon and text together, as the item appears at rest.
    var composite: NSImage
    /// The width of the status item. It is shared by every market in the rotation, so the
    /// coin stays in one place and the text starts at the same spot each time.
    var width: CGFloat
}

/// Draws the menu bar item inside the status bar button and animates the change from one
/// market to the next: the coin flips over to the next coin, the text crossfades and the
/// item's width glides to its new size.
///
/// A transition is a pure function of its progress (0…1), stepped by a timer, so every
/// frame can be reproduced exactly (see `debugTransitionFrame`).
final class MenuBarItemView: NSView {
    static let transitionDuration: CFTimeInterval = 0.5

    /// Called whenever the width the item needs changes, including on every animation frame.
    var onWidthChange: ((CGFloat) -> Void)?

    private(set) var face: BarFace?
    private var incoming: BarFace?
    private var progress: CGFloat = 1
    private var timer: Timer?
    private var completion: (() -> Void)?

    private let iconLayer = CALayer()
    private let textLayer = CALayer()
    private let incomingTextLayer = CALayer()

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        for sub in [iconLayer, textLayer, incomingTextLayer] {
            sub.actions = ["contents": NSNull(), "opacity": NSNull(), "bounds": NSNull(), "position": NSNull(), "transform": NSNull()]
            layer?.addSublayer(sub)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("MenuBarItemView is created in code") }

    /// Clicks belong to the status bar button underneath.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        apply(in: bounds.size)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        apply(in: bounds.size)
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        apply(in: bounds.size)
    }

    // MARK: Showing faces

    /// Shows `face` at once, ending any transition in progress.
    func show(_ face: BarFace) {
        stopTimer()
        completion = nil
        self.face = face
        incoming = nil
        progress = 1
        onWidthChange?(face.width)
        apply(in: bounds.size)
    }

    /// Animates from the current face to `face`, then calls `completion`.
    func transition(to face: BarFace, completion: @escaping () -> Void) {
        guard self.face != nil, window != nil else {
            show(face)
            completion()
            return
        }
        stopTimer()
        incoming = face
        progress = 0
        self.completion = completion
        let start = CACurrentMediaTime()
        let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                let p = CGFloat((CACurrentMediaTime() - start) / MenuBarItemView.transitionDuration)
                if p >= 1 { self.finish() } else { self.step(to: p) }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        step(to: 0)
    }

    private func step(to p: CGFloat) {
        progress = p
        onWidthChange?(currentWidth)
        apply(in: bounds.size)
    }

    private func finish() {
        guard let incoming else { return }
        let done = completion
        show(incoming)
        done?()
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    // MARK: Frames

    private static func easeIn(_ t: CGFloat) -> CGFloat { t * t }
    private static func easeOut(_ t: CGFloat) -> CGFloat { 1 - (1 - t) * (1 - t) * (1 - t) }
    private static func smooth(_ t: CGFloat) -> CGFloat { t * t * (3 - 2 * t) }
    private static func unit(_ t: CGFloat) -> CGFloat { min(1, max(0, t)) }

    /// The width the item needs at the current progress.
    private var currentWidth: CGFloat {
        guard let face else { return 0 }
        guard let incoming else { return face.width }
        let t = MenuBarItemView.easeOut(MenuBarItemView.unit(progress / 0.84))
        return face.width + (incoming.width - face.width) * t
    }

    /// Positions and fills the layers for the current progress, centred in `size`.
    private func apply(in size: CGSize) {
        guard let face else { return }
        let scale = window?.backingScaleFactor ?? 2
        let to = incoming ?? face
        let flipped = progress >= 0.45                  // the coin shows its new side from here on
        let shown = flipped ? to : face
        let x0 = ((size.width - currentWidth) / 2).rounded()
        let side = MenuBarRenderer.iconSide

        iconLayer.contentsScale = scale
        iconLayer.contents = shown.icon.flatMap { raster($0, scale: scale) }
        iconLayer.isHidden = shown.icon == nil
        iconLayer.bounds = CGRect(x: 0, y: 0, width: side, height: side)
        iconLayer.position = CGPoint(x: x0 + side / 2, y: size.height / 2)
        var squash: CGFloat = 1
        var iconOpacity: Float = 1
        if incoming != nil {
            if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                // No flip: the old coin fades out and the new one fades in.
                iconOpacity = Float(flipped ? MenuBarItemView.smooth(MenuBarItemView.unit((progress - 0.45) / 0.55))
                                            : 1 - MenuBarItemView.smooth(MenuBarItemView.unit(progress / 0.45)))
            } else if flipped {
                squash = sin(MenuBarItemView.easeOut(MenuBarItemView.unit((progress - 0.45) / 0.55)) * .pi / 2)
            } else {
                squash = cos(MenuBarItemView.easeIn(MenuBarItemView.unit(progress / 0.45)) * .pi / 2)
            }
        }
        iconLayer.opacity = iconOpacity
        iconLayer.setAffineTransform(CGAffineTransform(scaleX: max(0.02, squash), y: 1))

        func place(_ layer: CALayer, _ source: BarFace) {
            let textX = x0 + (shown.icon == nil ? 0 : side + MenuBarRenderer.gap)
            layer.contentsScale = scale
            layer.contents = raster(source.text, scale: scale)
            layer.bounds = CGRect(origin: .zero, size: source.text.size)
            layer.position = CGPoint(x: textX + source.text.size.width / 2, y: size.height / 2)
        }
        place(textLayer, face)
        if let incoming {
            place(incomingTextLayer, incoming)
            textLayer.opacity = Float(1 - MenuBarItemView.smooth(MenuBarItemView.unit(progress / 0.6)))
            incomingTextLayer.opacity = Float(MenuBarItemView.smooth(MenuBarItemView.unit((progress - 0.24) / 0.64)))
            incomingTextLayer.isHidden = false
        } else {
            textLayer.opacity = 1
            incomingTextLayer.isHidden = true
            incomingTextLayer.contents = nil
        }
    }

    /// Bitmaps of the faces' images, so a transition does not redraw the same text sixty
    /// times a second. Entries keep their image alive, which is what makes identity a safe key.
    private var rasterCache: [(image: NSImage, scale: CGFloat, appearance: NSAppearance.Name, bitmap: CGImage)] = []

    private func raster(_ image: NSImage, scale: CGFloat) -> CGImage? {
        let appearance = effectiveAppearance.name
        if let hit = rasterCache.first(where: { $0.image === image && $0.scale == scale && $0.appearance == appearance }) {
            return hit.bitmap
        }
        let size = image.size
        guard size.width > 0, size.height > 0,
              let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(ceil(size.width * scale)),
                                         pixelsHigh: Int(ceil(size.height * scale)), bitsPerSample: 8, samplesPerPixel: 4,
                                         hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                         bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        rep.size = size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        effectiveAppearance.performAsCurrentDrawingAppearance {
            image.recache()                 // dynamic colors must be resolved for this appearance
            image.draw(in: NSRect(origin: .zero, size: size))
        }
        NSGraphicsContext.restoreGraphicsState()
        guard let result = rep.cgImage else { return nil }
        if rasterCache.count >= 8 { rasterCache.removeFirst() }
        rasterCache.append((image, scale, appearance, result))
        return result
    }

    // MARK: Snapshots

    /// Used by the `--snapshot` developer mode: the transition to `next` at `progress`,
    /// drawn on a dark menu bar. Leaves the view as it was.
    func debugTransitionFrame(to next: BarFace, progress p: CGFloat, scale: CGFloat = 4) -> Data? {
        guard let face, timer == nil, let layer else { return nil }
        let pad: CGFloat = 8
        let size = CGSize(width: max(face.width, next.width) + pad * 2, height: bounds.height)
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale),
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let ctx = NSGraphicsContext(bitmapImageRep: rep)?.cgContext else { return nil }
        incoming = next
        progress = p
        apply(in: size)
        ctx.scaleBy(x: scale, y: scale)
        ctx.setFillColor(gray: 0.13, alpha: 1)
        ctx.fill(CGRect(origin: .zero, size: size))
        layer.render(in: ctx)
        incoming = nil
        progress = 1
        apply(in: bounds.size)
        return rep.representation(using: .png, properties: [:])
    }
}
