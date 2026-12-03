import Foundation

// MARK: - Market data

struct Market: Identifiable, Hashable {
    let name: String        // API name, e.g. "BTC" or "xyz:NVDA"
    let dex: String         // "" for the core Hyperliquid perp dex
    let szDecimals: Int
    let maxLeverage: Int

    var id: String { name }
    var symbol: String { Market.symbol(of: name) }

    static func symbol(of coin: String) -> String {
        if let i = coin.firstIndex(of: ":") { return String(coin[coin.index(after: i)...]) }
        return coin
    }

    static func dex(of coin: String) -> String {
        if let i = coin.firstIndex(of: ":") { return String(coin[..<i]) }
        return ""
    }
}

struct AssetCtx {
    var markPx: Double
    var prevDayPx: Double
    var funding: Double
    var dayNtlVlm: Double
    var openInterest: Double
}

struct Candle: Identifiable, Equatable {
    let t: Double           // open time, ms
    var o: Double
    var h: Double
    var l: Double
    var c: Double
    var v: Double

    var id: Double { t }
    var date: Date { Date(timeIntervalSince1970: t / 1000) }
    var isUp: Bool { c >= o }
}

enum ChartInterval: String, Codable, CaseIterable, Identifiable {
    case m5 = "5m", m15 = "15m", h1 = "1h", h4 = "4h", d1 = "1d"
    var id: String { rawValue }
    var seconds: Double {
        switch self {
        case .m5: return 300
        case .m15: return 900
        case .h1: return 3600
        case .h4: return 14400
        case .d1: return 86400
        }
    }
}

// MARK: - Account data

struct Position: Identifiable, Equatable {
    let coin: String
    let szi: Double                 // signed size
    let entryPx: Double
    let positionValue: Double
    let unrealizedPnl: Double
    let returnOnEquity: Double
    let liquidationPx: Double?
    let marginUsed: Double
    let leverage: Int
    let leverageType: String        // "cross" | "isolated"
    let fundingSinceOpen: Double

    var id: String { coin }
    var isLong: Bool { szi > 0 }
}

struct OpenOrder: Identifiable, Equatable {
    let oid: Int64
    let coin: String
    let side: String                // "B" buy, "A" sell
    let limitPx: Double
    let sz: Double
    let origSz: Double
    let timestamp: Double
    let isTrigger: Bool
    let triggerPx: Double
    let triggerCondition: String
    let isPositionTpsl: Bool
    let reduceOnly: Bool
    let orderType: String

    var id: Int64 { oid }
    var isBuy: Bool { side == "B" }
    var isTakeProfit: Bool { isTrigger && orderType.localizedCaseInsensitiveContains("take profit") }
    var isStopLoss: Bool { isTrigger && orderType.localizedCaseInsensitiveContains("stop") }

    /// True when the trigger fires on the price rising to `triggerPx`.
    var triggersAbove: Bool {
        if triggerCondition.localizedCaseInsensitiveContains("above") { return true }
        if triggerCondition.localizedCaseInsensitiveContains("below") { return false }
        // TP sell / SL buy fire on the way up.
        return isTakeProfit ? !isBuy : isBuy
    }
}

struct AccountSummary: Equatable {
    var accountValue: Double = 0
    var marginUsed: Double = 0
    var withdrawable: Double = 0
    var notional: Double = 0
}

// MARK: - Alerts & events

enum AlertDirection: String, Codable {
    case above, below
}

struct PriceAlert: Codable, Identifiable, Equatable {
    var id = UUID()
    var coin: String
    var direction: AlertDirection
    var price: Double
    var sound: String?              // nil → default alert sound from settings
    var repeats: Bool = false
    var note: String = ""
    var enabled: Bool = true
    var armed: Bool = true          // re-arms once price moves back across the level
    var lastTriggered: Date?
    var created = Date()
}

enum EventKind: String, Codable {
    case priceAlert, takeProfit, stopLoss, positionOpened, positionClosed
}

struct AppEvent: Codable, Identifiable, Equatable {
    var id = UUID()
    var date = Date()
    var kind: EventKind
    var coin: String
    var title: String
    var detail: String
}

// MARK: - Settings

enum RotationSource: String, Codable, CaseIterable, Identifiable {
    case positions, favorites, both
    var id: String { rawValue }
    var label: String {
        switch self {
        case .positions: return "My positions"
        case .favorites: return "Favorites"
        case .both: return "Positions + favorites"
        }
    }
}

struct AppSettings: Codable, Equatable {
    var wallet: String = ""
    var favorites: [String] = ["BTC", "ETH", "HYPE"]
    var selectedCoin: String = "BTC"
    var chartInterval: ChartInterval = .m15

    var rotationSource: RotationSource = .positions
    var rotationInterval: Double = 5
    // Menu bar layout (see MenuBarLayout.swift)
    var barPosition: BarLayout = BarPreset.classic.position
    var barNormal: BarLayout = BarPreset.classic.normal
    var barCustomPresets: [BarPreset] = []
    var barShowIcon: Bool = true
    var barDollarSign: Bool = true
    var barCompact: Bool = true
    var barColorize: Bool = true
    var barTextSize: BarTextSize = .medium

    var alertSound: String = "Glass"
    var takeProfitSound: String = "Hero"
    var stopLossSound: String = "Basso"
    var positionOpenedSound: String = "Pop"
    var positionClosedSound: String = "Tink"
    var volume: Double = 0.8
    var loopAlarm: Bool = false
    var notifications: Bool = true

    init() {}

    /// Tolerant decoding so settings survive fields being added in later versions.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func get<T: Decodable>(_ key: CodingKeys, _ fallback: T) -> T {
            ((try? c.decodeIfPresent(T.self, forKey: key)) ?? nil) ?? fallback
        }
        let d = AppSettings()
        wallet = get(.wallet, d.wallet)
        favorites = get(.favorites, d.favorites)
        selectedCoin = get(.selectedCoin, d.selectedCoin)
        chartInterval = get(.chartInterval, d.chartInterval)
        rotationSource = get(.rotationSource, d.rotationSource)
        rotationInterval = get(.rotationInterval, d.rotationInterval)
        barPosition = get(.barPosition, d.barPosition)
        barNormal = get(.barNormal, d.barNormal)
        barCustomPresets = get(.barCustomPresets, d.barCustomPresets)
        barShowIcon = get(.barShowIcon, d.barShowIcon)
        barDollarSign = get(.barDollarSign, d.barDollarSign)
        barCompact = get(.barCompact, d.barCompact)
        barColorize = get(.barColorize, d.barColorize)
        barTextSize = get(.barTextSize, d.barTextSize)
        alertSound = get(.alertSound, d.alertSound)
        takeProfitSound = get(.takeProfitSound, d.takeProfitSound)
        stopLossSound = get(.stopLossSound, d.stopLossSound)
        positionOpenedSound = get(.positionOpenedSound, d.positionOpenedSound)
        positionClosedSound = get(.positionClosedSound, d.positionClosedSound)
        volume = get(.volume, d.volume)
        loopAlarm = get(.loopAlarm, d.loopAlarm)
        notifications = get(.notifications, d.notifications)
    }
}

// MARK: - JSON helpers (the API encodes most numbers as strings)

func num(_ v: Any?) -> Double? {
    if let s = v as? String { return Double(s) }
    if let n = v as? NSNumber { return n.doubleValue }
    return nil
}

extension Position {
    init?(json: [String: Any]) {
        guard let p = json["position"] as? [String: Any],
              let coin = p["coin"] as? String,
              let szi = num(p["szi"]), szi != 0 else { return nil }
        let lev = p["leverage"] as? [String: Any]
        let funding = p["cumFunding"] as? [String: Any]
        self.init(
            coin: coin,
            szi: szi,
            entryPx: num(p["entryPx"]) ?? 0,
            positionValue: num(p["positionValue"]) ?? 0,
            unrealizedPnl: num(p["unrealizedPnl"]) ?? 0,
            returnOnEquity: num(p["returnOnEquity"]) ?? 0,
            liquidationPx: num(p["liquidationPx"]),
            marginUsed: num(p["marginUsed"]) ?? 0,
            leverage: Int(num(lev?["value"]) ?? 1),
            leverageType: lev?["type"] as? String ?? "cross",
            fundingSinceOpen: num(funding?["sinceOpen"]) ?? 0
        )
    }
}

extension OpenOrder {
    init?(json o: [String: Any]) {
        guard let coin = o["coin"] as? String,
              let oid = (o["oid"] as? NSNumber)?.int64Value else { return nil }
        self.init(
            oid: oid,
            coin: coin,
            side: o["side"] as? String ?? "B",
            limitPx: num(o["limitPx"]) ?? 0,
            sz: num(o["sz"]) ?? 0,
            origSz: num(o["origSz"]) ?? 0,
            timestamp: num(o["timestamp"]) ?? 0,
            isTrigger: o["isTrigger"] as? Bool ?? false,
            triggerPx: num(o["triggerPx"]) ?? 0,
            triggerCondition: o["triggerCondition"] as? String ?? "",
            isPositionTpsl: o["isPositionTpsl"] as? Bool ?? false,
            reduceOnly: o["reduceOnly"] as? Bool ?? false,
            orderType: o["orderType"] as? String ?? "Limit"
        )
    }
}

extension Candle {
    init?(json c: [String: Any]) {
        guard let t = num(c["t"]), let o = num(c["o"]), let h = num(c["h"]),
              let l = num(c["l"]), let cl = num(c["c"]) else { return nil }
        self.init(t: t, o: o, h: h, l: l, c: cl, v: num(c["v"]) ?? 0)
    }
}
