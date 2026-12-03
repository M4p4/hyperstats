import AppKit

/// The live numbers the menu bar item shows for one market.
struct BarContext {
    var coin: String
    var price: Double?
    var dayChange: Double?
    var position: Position?
}

struct BarSegment: Equatable {
    enum Kind { case plain, label, value }
    enum Tint { case up, down }

    var text: String
    var kind: Kind
    /// nil → the menu bar's normal text color.
    var tint: Tint?
}

/// The two lines of the menu bar item:
///   with a position:  "BTC 53,944" over "PnL -$16.87"
///   without:          "BTC 53,944" over "24h +1.23%"
struct BarContent {
    var top: [BarSegment]
    var bottom: [BarSegment]

    init(context ctx: BarContext) {
        top = [BarSegment(text: Market.symbol(of: ctx.coin), kind: .plain, tint: nil)]
        if let price = ctx.price {
            top.append(BarSegment(text: fmtPrice(price), kind: .value, tint: nil))
        }
        if let p = ctx.position {
            bottom = [
                BarSegment(text: "PnL", kind: .label, tint: nil),
                BarSegment(text: fmtBarMoney(p.unrealizedPnl, dollar: true), kind: .value, tint: p.unrealizedPnl >= 0 ? .up : .down),
            ]
        } else if let change = ctx.dayChange {
            bottom = [
                BarSegment(text: "24h", kind: .label, tint: nil),
                BarSegment(text: fmtPct(change), kind: .value, tint: change >= 0 ? .up : .down),
            ]
        } else {
            bottom = []
        }
    }

    var plainText: String {
        [top, bottom].filter { !$0.isEmpty }.map { $0.map(\.text).joined(separator: " ") }.joined(separator: " / ")
    }

    var signature: String {
        func sig(_ segs: [BarSegment]) -> String { segs.map { "\($0.text)~\(String(describing: $0.tint))" }.joined(separator: ",") }
        return "\(sig(top))|\(sig(bottom))"
    }

    mutating func prependBell() {
        top.insert(BarSegment(text: "🔔", kind: .plain, tint: nil), at: 0)
    }
}

/// Draws the menu bar item image.
enum MenuBarRenderer {
    private static let iconSide: CGFloat = 16
    private static let gap: CGFloat = 5
    private static let topPointSize: CGFloat = 9
    private static let bottomPointSize: CGFloat = 9.5
    /// Distance from the bar's edge to the text (bottom baseline / top of capitals).
    private static let edgeInset: CGFloat = 1.5

    /// Draws a line of text with its baseline at `baseline`, whatever fonts it mixes.
    private static func draw(_ text: NSAttributedString, x: CGFloat, baseline: CGFloat) {
        var ascent: CGFloat = 0, descent: CGFloat = 0, leading: CGFloat = 0
        _ = CTLineGetTypographicBounds(CTLineCreateWithAttributedString(text), &ascent, &descent, &leading)
        text.draw(at: NSPoint(x: x, y: baseline - descent))
    }

    private static func color(_ tint: BarSegment.Tint?) -> NSColor? {
        switch tint {
        case .up: return NSColor(Theme.up)
        case .down: return NSColor(Theme.down)
        case nil: return nil
        }
    }

    /// Builds one line. Colors that depend on the menu bar appearance are resolved at draw time.
    private static func line(_ segments: [BarSegment], size: CGFloat, labelSize: CGFloat, emphasized: Bool) -> NSAttributedString {
        let out = NSMutableAttributedString()
        let valueFont = NSFont.monospacedDigitSystemFont(ofSize: size, weight: emphasized ? .bold : .semibold)
        let plainFont = NSFont.monospacedDigitSystemFont(ofSize: size, weight: emphasized ? .semibold : .medium)
        let labelFont = NSFont.systemFont(ofSize: labelSize, weight: .semibold)
        for (i, seg) in segments.enumerated() {
            if i > 0 { out.append(NSAttributedString(string: " ", attributes: [.font: labelFont])) }
            let attrs: [NSAttributedString.Key: Any]
            switch seg.kind {
            case .label:
                attrs = [.font: labelFont, .foregroundColor: NSColor.labelColor.withAlphaComponent(0.6)]
            case .plain:
                attrs = [.font: plainFont, .foregroundColor: color(seg.tint) ?? NSColor.labelColor.withAlphaComponent(0.88)]
            case .value:
                attrs = [.font: valueFont, .foregroundColor: color(seg.tint) ?? NSColor.labelColor]
            }
            out.append(NSAttributedString(string: seg.text, attributes: attrs))
        }
        return out
    }

    static func image(icon: NSImage?, content: BarContent, height: CGFloat) -> NSImage {
        let single = content.bottom.isEmpty          // no data yet for the second line
        let textX = icon == nil ? 0 : iconSide + gap

        // Sizes are measured up front; the strings are rebuilt inside the drawing handler so
        // that dynamic colors pick up the appearance the image is actually drawn in.
        func lines() -> (NSAttributedString, NSAttributedString) {
            if single {
                return (line(content.top, size: 12.5, labelSize: 11.5, emphasized: false), NSAttributedString())
            }
            // The label uses the value's size so "PnL" and the number read as one line of text.
            return (line(content.top, size: topPointSize, labelSize: topPointSize, emphasized: false),
                    line(content.bottom, size: bottomPointSize, labelSize: bottomPointSize, emphasized: true))
        }
        let (measureTop, measureBottom) = lines()
        let topSize = measureTop.size(), bottomSize = measureBottom.size()
        let textWidth = ceil(max(topSize.width, bottomSize.width))

        let image = NSImage(size: NSSize(width: textX + textWidth + 1, height: height), flipped: false) { rect in
            icon?.draw(in: NSRect(x: 0, y: (rect.height - iconSide) / 2, width: iconSide, height: iconSide))
            let (top, bottom) = lines()
            if single {
                top.draw(at: NSPoint(x: textX, y: (rect.height - topSize.height) / 2))
            } else {
                // Place the lines by baseline rather than by line box: the bottom line sits just
                // above the lower edge and the top line's capitals just below the upper edge,
                // which leaves the largest possible gap between them.
                let margin = max(0, (rect.height - 22) / 2) + edgeInset
                let topCap = NSFont.monospacedDigitSystemFont(ofSize: topPointSize, weight: .semibold).capHeight
                draw(bottom, x: textX, baseline: margin)
                draw(top, x: textX, baseline: rect.height - margin - topCap)
            }
            return true
        }
        image.isTemplate = false
        return image
    }
}
