import AppKit

// MARK: - Layout model

/// One building block of the menu bar item.
enum BarToken: String, Codable, CaseIterable, Identifiable {
    // Market data
    case symbol, price, change, changeParen, funding, volume
    // Position data
    case pnl, roe, roeParen, side, leverage, size, value, entry, liq
    // Fixed text
    case lblPnl, lblRoe, lbl24h, lblPrice, lblEntry, lblLiq, lblVol, dot

    var id: String { rawValue }

    /// Name shown on the block in the configurator.
    var title: String {
        switch self {
        case .symbol: return "Symbol"
        case .price: return "Price"
        case .change: return "24h %"
        case .changeParen: return "(24h %)"
        case .funding: return "Funding"
        case .volume: return "24h volume"
        case .pnl: return "PnL $"
        case .roe: return "ROE %"
        case .roeParen: return "(ROE %)"
        case .side: return "Long / Short"
        case .leverage: return "Leverage"
        case .size: return "Size"
        case .value: return "Position value"
        case .entry: return "Entry price"
        case .liq: return "Liq. price"
        case .lblPnl: return "“PnL”"
        case .lblRoe: return "“ROE”"
        case .lbl24h: return "“24h”"
        case .lblPrice: return "“Price”"
        case .lblEntry: return "“Entry”"
        case .lblLiq: return "“Liq”"
        case .lblVol: return "“Vol”"
        case .dot: return "·"
        }
    }

    /// Fixed words and separators, as opposed to live numbers.
    var isLabel: Bool {
        switch self {
        case .lblPnl, .lblRoe, .lbl24h, .lblPrice, .lblEntry, .lblLiq, .lblVol, .dot: return true
        default: return false
        }
    }

    /// Only meaningful for a market you hold a position in.
    var needsPosition: Bool {
        switch self {
        case .pnl, .roe, .roeParen, .side, .leverage, .size, .value, .entry, .liq, .lblPnl, .lblRoe, .lblEntry, .lblLiq: return true
        default: return false
        }
    }
}

/// What to show for one state. With `singleLine`, both rows are joined into one line.
struct BarLayout: Codable, Equatable {
    var top: [BarToken]
    var bottom: [BarToken]
    var singleLine = false

    init(top: [BarToken], bottom: [BarToken], singleLine: Bool = false) {
        self.top = top
        self.bottom = bottom
        self.singleLine = singleLine
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        top = try c.decode([BarToken].self, forKey: .top)
        bottom = try c.decode([BarToken].self, forKey: .bottom)
        singleLine = (try? c.decodeIfPresent(Bool.self, forKey: .singleLine)) ?? false
    }

    var all: [BarToken] { top + bottom }
}

/// A saved pair of layouts: one for markets with a position, one for markets without.
struct BarPreset: Codable, Equatable, Identifiable {
    var id = UUID()
    var name: String
    var position: BarLayout
    var normal: BarLayout

    static let classic = BarPreset(
        id: UUID(uuidString: "00000000-0000-0000-0000-000000000002")!,
        name: "Symbol + price",
        position: BarLayout(top: [.symbol, .price], bottom: [.lblPnl, .pnl]),
        normal: BarLayout(top: [.symbol, .price], bottom: [.lbl24h, .change])
    )

    static let sideAndLeverage = BarPreset(
        id: UUID(uuidString: "00000000-0000-0000-0000-000000000008")!,
        name: "Side + leverage",
        position: BarLayout(top: [.side, .leverage, .dot, .lblPnl], bottom: [.pnl, .roeParen]),
        normal: BarLayout(top: [.symbol, .dot, .lbl24h], bottom: [.price, .changeParen])
    )

    static let oneLine = BarPreset(
        id: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!,
        name: "One line",
        position: BarLayout(top: [.symbol, .pnl, .roeParen], bottom: [], singleLine: true),
        normal: BarLayout(top: [.symbol, .price, .changeParen], bottom: [], singleLine: true)
    )

    static let builtIns = [classic, sideAndLeverage, oneLine]
}

enum BarTextSize: String, Codable, CaseIterable, Identifiable {
    case small, medium, large
    var id: String { rawValue }
    var label: String { rawValue.capitalized }

    /// (top line, bottom line, label) point sizes for two lines.
    var twoLine: (top: CGFloat, bottom: CGFloat, label: CGFloat) {
        switch self {
        case .small: return (8.5, 9, 8)
        case .medium: return (9.5, 10, 9)
        case .large: return (10, 10.5, 9.5)
        }
    }

    /// (text, label) point sizes for one line.
    var oneLine: (text: CGFloat, label: CGFloat) {
        switch self {
        case .small: return (11.5, 10.5)
        case .medium: return (12.5, 11.5)
        case .large: return (13.5, 12.5)
        }
    }
}

// MARK: - Content

/// The live numbers for one market.
struct BarContext {
    var coin: String
    var price: Double?
    var dayChange: Double?
    var funding: Double?
    var volume: Double?
    var position: Position?
}

struct BarSegment: Equatable {
    enum Kind { case plain, label, value }
    var text: String
    var kind: Kind
    /// nil → the menu bar's normal text color.
    var tint: Tint?

    enum Tint { case up, down, warn }
}

/// A layout resolved against live data: the text runs for each line, ready to draw.
struct BarContent {
    var top: [BarSegment]
    var bottom: [BarSegment]
    var textSize: BarTextSize

    init(context ctx: BarContext, settings s: AppSettings) {
        let layout = ctx.position != nil ? s.barPosition : s.barNormal
        func resolve(_ tokens: [BarToken]) -> [BarSegment] {
            tokens.compactMap { BarContent.segment($0, ctx, s) }
        }
        if layout.singleLine {
            top = resolve(layout.all)
            bottom = []
        } else {
            top = resolve(layout.top)
            bottom = resolve(layout.bottom)
        }
        textSize = s.barTextSize
        // Never render a completely empty item.
        if top.isEmpty && bottom.isEmpty && !s.barShowIcon {
            top = [BarSegment(text: Market.symbol(of: ctx.coin), kind: .plain, tint: nil)]
        }
    }

    var isSingleLine: Bool { top.isEmpty || bottom.isEmpty }

    var plainText: String {
        [top, bottom].filter { !$0.isEmpty }.map { $0.map(\.text).joined(separator: " ") }.joined(separator: " / ")
    }

    var signature: String {
        func sig(_ segs: [BarSegment]) -> String { segs.map { "\($0.text)~\($0.kind)~\(String(describing: $0.tint))" }.joined(separator: ",") }
        return "\(sig(top))|\(sig(bottom))|\(textSize.rawValue)"
    }

    mutating func prependBell() {
        let bell = BarSegment(text: "🔔", kind: .plain, tint: nil)
        if top.isEmpty && !bottom.isEmpty { bottom.insert(bell, at: 0) } else { top.insert(bell, at: 0) }
    }

    private static func segment(_ token: BarToken, _ ctx: BarContext, _ s: AppSettings) -> BarSegment? {
        func tint(_ v: Double) -> BarSegment.Tint? { s.barColorize ? (v >= 0 ? .up : .down) : nil }
        func plain(_ t: String) -> BarSegment { BarSegment(text: t, kind: .plain, tint: nil) }
        func label(_ t: String) -> BarSegment { BarSegment(text: t, kind: .label, tint: nil) }
        func value(_ t: String, _ v: Double) -> BarSegment { BarSegment(text: t, kind: .value, tint: tint(v)) }
        let p = ctx.position

        switch token {
        case .symbol: return plain(Market.symbol(of: ctx.coin))
        case .price: return ctx.price.map { BarSegment(text: fmtPrice($0), kind: .value, tint: nil) }
        case .change: return ctx.dayChange.map { value(fmtPct($0), $0) }
        case .changeParen: return ctx.dayChange.map { value("(\(fmtPct($0, decimals: 1)))", $0) }
        case .funding: return ctx.funding.map { value(fmtPct($0, decimals: 4), $0) }
        case .volume: return ctx.volume.map { BarSegment(text: fmtCompactUSD($0), kind: .value, tint: nil) }
        case .pnl: return p.map { value(fmtBarMoney($0.unrealizedPnl, dollar: s.barDollarSign, compact: s.barCompact), $0.unrealizedPnl) }
        case .roe: return p.map { value(fmtPct($0.returnOnEquity, decimals: 1), $0.returnOnEquity) }
        case .roeParen: return p.map { value("(\(fmtPct($0.returnOnEquity, decimals: 1)))", $0.returnOnEquity) }
        case .side: return p.map { value($0.isLong ? "LONG" : "SHORT", $0.isLong ? 1 : -1) }
        case .leverage: return p.map { label("\($0.leverage)x") }
        case .size: return p.map { plain(fmtSize($0.szi)) }
        case .value: return p.map { plain(s.barCompact ? fmtCompactUSD($0.positionValue) : fmtUSD($0.positionValue)) }
        case .entry: return p.map { plain(fmtPrice($0.entryPx)) }
        case .liq: return p.flatMap { $0.liquidationPx }.map { BarSegment(text: fmtPrice($0), kind: .value, tint: s.barColorize ? .warn : nil) }
        case .lblPnl: return label("PnL")
        case .lblRoe: return label("ROE")
        case .lbl24h: return label("24h")
        case .lblPrice: return label("Price")
        case .lblEntry: return label("Entry")
        case .lblLiq: return label("Liq")
        case .lblVol: return label("Vol")
        case .dot: return label("·")
        }
    }
}

// MARK: - Drawing

/// Draws the menu bar item. Shared by the real status item and the preview in Settings.
enum MenuBarRenderer {
    private static let iconSide: CGFloat = 16
    private static let gap: CGFloat = 5

    private static func color(_ tint: BarSegment.Tint?) -> NSColor? {
        switch tint {
        case .up: return NSColor(Theme.up)
        case .down: return NSColor(Theme.down)
        case .warn: return NSColor(Theme.warn)
        case nil: return nil
        }
    }

    /// Builds one line. Colors that depend on the menu bar appearance are resolved at draw time.
    private static func line(_ segments: [BarSegment], size: CGFloat, labelSize: CGFloat, emphasized: Bool) -> NSAttributedString {
        let out = NSMutableAttributedString()
        let textFont = NSFont.monospacedDigitSystemFont(ofSize: size, weight: emphasized ? .bold : .semibold)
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
                attrs = [.font: textFont, .foregroundColor: color(seg.tint) ?? NSColor.labelColor]
            }
            out.append(NSAttributedString(string: seg.text, attributes: attrs))
        }
        return out
    }

    static func image(icon: NSImage?, content: BarContent, height: CGFloat) -> NSImage {
        let single = content.isSingleLine
        let textX = icon == nil ? 0 : iconSide + gap

        // Sizes are measured up front; the strings are rebuilt inside the drawing handler so
        // that dynamic colors pick up the appearance the image is actually drawn in.
        func lines() -> (NSAttributedString, NSAttributedString) {
            if single {
                let s = content.textSize.oneLine
                let segs = content.top.isEmpty ? content.bottom : content.top
                return (line(segs, size: s.text, labelSize: s.label, emphasized: false), NSAttributedString())
            }
            let s = content.textSize.twoLine
            return (line(content.top, size: s.top, labelSize: s.label, emphasized: false),
                    line(content.bottom, size: s.bottom, labelSize: s.label, emphasized: true))
        }
        let (measureTop, measureBottom) = lines()
        let topSize = measureTop.size(), bottomSize = measureBottom.size()
        let textWidth = ceil(max(topSize.width, bottomSize.width))
        let width = max(textX + textWidth + (textWidth > 0 ? 1 : 0), icon == nil ? 4 : iconSide)

        let image = NSImage(size: NSSize(width: width, height: height), flipped: false) { rect in
            icon?.draw(in: NSRect(x: 0, y: (rect.height - iconSide) / 2, width: iconSide, height: iconSide))
            let (top, bottom) = lines()
            if single {
                top.draw(at: NSPoint(x: textX, y: (rect.height - topSize.height) / 2))
            } else {
                // The two lines overlap slightly: their combined line height is taller than the bar.
                let overlap = max(2.5, topSize.height + bottomSize.height - rect.height + 0.5)
                let y0 = (rect.height - (topSize.height + bottomSize.height - overlap)) / 2
                bottom.draw(at: NSPoint(x: textX, y: y0))
                top.draw(at: NSPoint(x: textX, y: y0 + bottomSize.height - overlap))
            }
            return true
        }
        image.isTemplate = false
        return image
    }
}
