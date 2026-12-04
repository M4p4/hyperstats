import AppKit
import Combine
import Foundation

enum AppTab: String, CaseIterable {
    case chart, alerts, settings
}

enum PickerTarget {
    case chart
    case alert
}

@MainActor
final class AppStore: ObservableObject {
    // Persisted
    @Published var settings: AppSettings { didSet { if settings != oldValue { persistSettings() } } }
    @Published var alerts: [PriceAlert] { didSet { if alerts != oldValue { persistAlerts() } } }
    @Published var events: [AppEvent] { didSet { if events != oldValue { persistEvents() } } }

    // Market data
    @Published private(set) var markets: [Market] = []
    @Published private(set) var ctxs: [String: AssetCtx] = [:]
    @Published private(set) var mids: [String: Double] = [:]
    @Published private(set) var marketsLoaded = false
    @Published private(set) var marketError: String?
    @Published private(set) var lastPriceUpdate: Date?

    // Account data
    @Published private(set) var positions: [Position] = []
    @Published private(set) var orders: [OpenOrder] = []
    @Published private(set) var account: AccountSummary?
    @Published private(set) var streamConnected = false
    @Published private(set) var accountLoaded = false

    // Chart
    @Published private(set) var candles: [Candle] = []
    @Published private(set) var candlesKey = ""
    @Published private(set) var candlesLoading = false
    @Published private(set) var candlesError: String?

    /// Recent closes per watchlist coin, for the sidebar sparklines.
    @Published private(set) var sparks: [String: [Double]] = [:]
    private var sparkLoadedAt: [String: Date] = [:]

    // UI state
    @Published var tab: AppTab = .chart
    @Published var picker: PickerTarget?
    @Published var alertDraftCoin: String = "BTC"
    @Published var popoverVisible = false
    @Published private(set) var activeAlarm: AppEvent?

    private let defaults: UserDefaults
    private let stream = UserStream()
    private var marketsByDex: [String: [Market]] = [:]
    private var dexNames: [String] = []
    private var loops: [Task<Void, Never>] = []
    private var lastCandleLoad = Date.distantPast
    private var havePositionBaseline = false
    private var haveOrderBaseline = false
    private var notifiedOids = Set<Int64>()
    private var recentTriggers: [String: Date] = [:]
    private var streamStarted = Date()
    private let candleCount = 90

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        settings = AppStore.load(AppSettings.self, "settings", defaults) ?? AppSettings()
        alerts = AppStore.load([PriceAlert].self, "alerts", defaults) ?? []
        events = AppStore.load([AppEvent].self, "events", defaults) ?? []
        alertDraftCoin = settings.selectedCoin

        stream.onMessage = { [weak self] channel, data in self?.handleStream(channel: channel, data: data) }
        stream.onConnectionChange = { [weak self] connected in self?.streamConnected = connected }
    }

    // MARK: Lifecycle

    func start() {
        guard loops.isEmpty else { return }
        restartStream()
        loops = [
            Task { [weak self] in await self?.marketsLoop() },
            Task { [weak self] in await self?.midsLoop() },
            Task { [weak self] in await self?.candleLoop() },
            Task { [weak self] in await self?.sparkLoop() },
        ]
    }

    var hasWallet: Bool { isValidWallet(settings.wallet) }

    func setWallet(_ wallet: String) {
        let trimmed = wallet.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed != settings.wallet else { return }
        settings.wallet = trimmed
        restartStream()
    }

    private func restartStream() {
        guard !demoMode else { return }
        positions = []
        orders = []
        account = nil
        accountLoaded = false
        havePositionBaseline = false
        haveOrderBaseline = false
        notifiedOids = []
        streamStarted = Date()
        stream.start(user: hasWallet ? settings.wallet : nil)
    }

    // MARK: Lookups

    func market(_ coin: String) -> Market? { markets.first { $0.name == coin } }

    func price(_ coin: String) -> Double? { mids[coin] ?? ctxs[coin]?.markPx }

    /// 24h change as a fraction.
    func dayChange(_ coin: String) -> Double? {
        guard let p = price(coin), let prev = ctxs[coin]?.prevDayPx, prev > 0 else { return nil }
        return (p - prev) / prev
    }

    func position(_ coin: String) -> Position? { positions.first { $0.coin == coin } }

    /// Everything the menu bar layout can show for one market.
    func barContext(for coin: String) -> BarContext {
        BarContext(coin: coin, price: price(coin), dayChange: dayChange(coin), position: position(coin))
    }

    var totalUnrealizedPnl: Double { positions.reduce(0) { $0 + $1.unrealizedPnl } }

    /// Trigger orders that would close (part of) the position on `coin`.
    func tpslOrders(for position: Position) -> [OpenOrder] {
        orders.filter { o in
            o.isTrigger && o.coin == position.coin && (o.isBuy != position.isLong) && (o.reduceOnly || o.isPositionTpsl)
        }.sorted { $0.triggerPx > $1.triggerPx }
    }

    /// Orders not shown as a position's TP/SL.
    var otherOrders: [OpenOrder] {
        let attached = Set(positions.flatMap { tpslOrders(for: $0) }.map(\.oid))
        return orders.filter { !attached.contains($0.oid) }.sorted { $0.timestamp > $1.timestamp }
    }

    func isFavorite(_ coin: String) -> Bool { settings.favorites.contains(coin) }

    func toggleFavorite(_ coin: String) {
        if let i = settings.favorites.firstIndex(of: coin) {
            settings.favorites.remove(at: i)
        } else {
            settings.favorites.append(coin)
        }
    }

    /// Favorites you hold no position in, shown as the sidebar watchlist.
    var watchlist: [String] {
        let held = Set(positions.map(\.coin))
        return settings.favorites.filter { !held.contains($0) }
    }

    func select(_ coin: String) {
        guard coin != settings.selectedCoin else { return }
        settings.selectedCoin = coin
    }

    // MARK: Market loops

    private func marketsLoop() async {
        // Initial load: core dex first so the UI is usable fast, then builder dexes.
        while !Task.isCancelled && !marketsLoaded {
            do {
                let core = try await HyperliquidAPI.marketsAndCtxs(dex: "")
                apply(dex: "", markets: core.markets, ctxs: core.ctxs)
                marketsLoaded = true
                marketError = nil
            } catch {
                marketError = error.localizedDescription
                try? await Task.sleep(nanoseconds: 5_000_000_000)
            }
        }
        dexNames = (try? await HyperliquidAPI.perpDexNames()) ?? []
        var emptyDexes = Set<String>()
        for dex in dexNames {
            if Task.isCancelled { return }
            if let r = try? await HyperliquidAPI.marketsAndCtxs(dex: dex) {
                apply(dex: dex, markets: r.markets, ctxs: r.ctxs)
                if r.markets.isEmpty { emptyDexes.insert(dex) }
            }
            try? await Task.sleep(nanoseconds: 250_000_000)
        }
        // Dexes whose markets are all delisted don't need refreshing.
        dexNames.removeAll { emptyDexes.contains($0) }

        // Steady state: core every 30s, one builder dex in each of the other 10s slots.
        var tick = 0
        var dexCursor = 0
        while !Task.isCancelled {
            try? await Task.sleep(nanoseconds: 10_000_000_000)
            tick += 1
            if dexNames.isEmpty, tick % 30 == 0 {
                dexNames = (try? await HyperliquidAPI.perpDexNames()) ?? []
            }
            let dex: String
            if tick % 3 == 0 || dexNames.isEmpty {
                dex = ""
            } else {
                dex = dexNames[dexCursor % dexNames.count]
                dexCursor += 1
            }
            if let r = try? await HyperliquidAPI.marketsAndCtxs(dex: dex) {
                apply(dex: dex, markets: r.markets, ctxs: r.ctxs)
            }
        }
    }

    private func apply(dex: String, markets list: [Market], ctxs new: [String: AssetCtx]) {
        marketsByDex[dex] = list
        var merged = ctxs
        for (k, v) in new { merged[k] = v }
        ctxs = merged
        let all = marketsByDex.values.flatMap { $0 }
        markets = all.sorted { (merged[$0.name]?.dayNtlVlm ?? 0) > (merged[$1.name]?.dayNtlVlm ?? 0) }
        refreshDemo()
    }

    private func midsLoop() async {
        var failures = 0
        while !Task.isCancelled {
            do {
                let fresh = try await HyperliquidAPI.allMids()
                failures = 0
                if fresh != mids { mids = fresh }
                lastPriceUpdate = Date()
                if marketsLoaded { marketError = nil }
                refreshDemo()
                evaluateAlerts()
                detectTriggeredOrdersByPrice()
                updateLiveCandle()
            } catch {
                failures += 1
                if failures >= 3 { marketError = error.localizedDescription }
            }
            let delay: UInt64 = failures > 0 ? 6_000_000_000 : 3_000_000_000
            try? await Task.sleep(nanoseconds: delay)
        }
    }

    // MARK: Candles

    private var wantedCandlesKey: String { "\(settings.selectedCoin)|\(settings.chartInterval.rawValue)" }

    private func candleLoop() async {
        while !Task.isCancelled {
            let key = wantedCandlesKey
            let visible = popoverVisible && tab == .chart
            let stale = Date().timeIntervalSince(lastCandleLoad) > 20
            if visible && (key != candlesKey || stale) {
                await loadCandles(key: key)
            }
            try? await Task.sleep(nanoseconds: 400_000_000)
        }
    }

    func loadCandles(key: String) async {
        let coin = settings.selectedCoin
        let interval = settings.chartInterval
        if key != candlesKey {
            candles = []
            candlesKey = key
            candlesError = nil
        }
        candlesLoading = true
        defer { candlesLoading = false }
        do {
            let result = try await HyperliquidAPI.candles(coin: coin, interval: interval, count: candleCount)
            lastCandleLoad = Date()
            guard key == wantedCandlesKey else { return }       // selection changed while loading
            candles = Array(result.suffix(candleCount))
            candlesError = result.isEmpty ? "No chart data for this market yet" : nil
            updateLiveCandle()
        } catch {
            lastCandleLoad = Date().addingTimeInterval(-14)      // retry in ~6s
            if candles.isEmpty { candlesError = error.localizedDescription }
        }
    }

    /// Loads 24 hourly closes for each watchlist coin, refreshed every 5 minutes while visible.
    private func sparkLoop() async {
        while !Task.isCancelled {
            if popoverVisible {
                for coin in watchlist.prefix(15) {
                    if let at = sparkLoadedAt[coin], Date().timeIntervalSince(at) < 300 { continue }
                    sparkLoadedAt[coin] = Date()
                    if let candles = try? await HyperliquidAPI.candles(coin: coin, interval: .h1, count: 24), candles.count > 1 {
                        sparks[coin] = candles.map(\.c)
                    } else {
                        sparkLoadedAt[coin] = Date().addingTimeInterval(-240)       // retry in a minute
                    }
                    try? await Task.sleep(nanoseconds: 300_000_000)
                }
            }
            try? await Task.sleep(nanoseconds: 2_000_000_000)
        }
    }

    /// Keeps the newest candle moving between snapshot reloads.
    private func updateLiveCandle() {
        guard candlesKey == wantedCandlesKey, var last = candles.last,
              let p = mids[settings.selectedCoin] else { return }
        let ms = settings.chartInterval.seconds * 1000
        let bucket = floor(Date().timeIntervalSince1970 * 1000 / ms) * ms
        if bucket > last.t {
            var next = candles
            next.append(Candle(t: bucket, o: last.c, h: max(last.c, p), l: min(last.c, p), c: p, v: 0))
            if next.count > candleCount { next.removeFirst(next.count - candleCount) }
            candles = next
        } else if last.c != p {
            last.c = p
            last.h = max(last.h, p)
            last.l = min(last.l, p)
            candles[candles.count - 1] = last
        }
    }

    // MARK: Account stream

    private func handleStream(channel: String, data: Any) {
        let wallet = settings.wallet.lowercased()
        switch channel {
        case "allDexsClearinghouseState":
            guard let d = data as? [String: Any],
                  (d["user"] as? String)?.lowercased() == wallet,
                  let states = d["clearinghouseStates"] as? [[Any]] else { return }
            var summary = AccountSummary()
            var fresh: [Position] = []
            for pair in states {
                guard pair.count >= 2, let state = pair[1] as? [String: Any] else { continue }
                if let m = state["marginSummary"] as? [String: Any] {
                    summary.accountValue += num(m["accountValue"]) ?? 0
                    summary.marginUsed += num(m["totalMarginUsed"]) ?? 0
                    summary.notional += num(m["totalNtlPos"]) ?? 0
                }
                summary.withdrawable += num(state["withdrawable"]) ?? 0
                for raw in state["assetPositions"] as? [[String: Any]] ?? [] {
                    if let p = Position(json: raw) { fresh.append(p) }
                }
            }
            fresh.sort { abs($0.positionValue) > abs($1.positionValue) }
            diffPositions(old: positions, new: fresh)
            if fresh != positions { positions = fresh }
            if account != summary { account = summary }
            accountLoaded = true

        case "openOrders":
            guard let d = data as? [String: Any],
                  (d["user"] as? String)?.lowercased() == wallet,
                  let raw = d["orders"] as? [[String: Any]] else { return }
            let fresh = raw.compactMap(OpenOrder.init(json:))
            diffOrders(old: orders, new: fresh)
            if fresh != orders { orders = fresh }

        case "orderUpdates":
            guard let updates = data as? [[String: Any]] else { return }
            for u in updates {
                guard (u["status"] as? String) == "triggered",
                      let o = u["order"] as? [String: Any],
                      let oid = (o["oid"] as? NSNumber)?.int64Value else { continue }
                // Ignore history replayed on (re)connect.
                if let ts = num(u["statusTimestamp"]), ts / 1000 < streamStarted.timeIntervalSince1970 - 5 { continue }
                if let known = orders.first(where: { $0.oid == oid }) ?? pendingRemoved[oid] {
                    orderTriggered(known)
                }
            }

        default:
            break
        }
    }

    /// Trigger orders that vanished from the book recently; kept briefly so a late
    /// "triggered" status update (or a price check) can still be matched to them.
    private var pendingRemoved: [Int64: OpenOrder] = [:]
    private var pendingRemovedAt: [Int64: Date] = [:]

    private func diffPositions(old: [Position], new: [Position]) {
        guard havePositionBaseline else {
            havePositionBaseline = true
            return
        }
        let oldCoins = Dictionary(old.map { ($0.coin, $0) }, uniquingKeysWith: { a, _ in a })
        let newCoins = Dictionary(new.map { ($0.coin, $0) }, uniquingKeysWith: { a, _ in a })
        for p in new where oldCoins[p.coin] == nil {
            fire(AppEvent(kind: .positionOpened, coin: p.coin,
                          title: "Opened \(Market.symbol(of: p.coin)) \(p.isLong ? "long" : "short")",
                          detail: "\(fmtSize(p.szi)) @ \(fmtPrice(p.entryPx)) · \(p.leverage)x"))
        }
        for p in old where newCoins[p.coin] == nil {
            let event = AppEvent(kind: .positionClosed, coin: p.coin,
                                 title: "Closed \(Market.symbol(of: p.coin)) \(p.isLong ? "long" : "short")",
                                 detail: "Last unrealized PnL \(fmtUSD(p.unrealizedPnl, signed: true))")
            // If a TP/SL just fired for this coin, its own alert already covers the close.
            Task { [weak self] in
                try? await Task.sleep(nanoseconds: 2_500_000_000)
                guard let self else { return }
                if let t = self.recentTriggers[p.coin], Date().timeIntervalSince(t) < 20 {
                    self.record(event)
                } else {
                    self.fire(event)
                }
            }
        }
    }

    private func diffOrders(old: [OpenOrder], new: [OpenOrder]) {
        guard haveOrderBaseline else {
            haveOrderBaseline = true
            return
        }
        let remaining = Set(new.map(\.oid))
        let now = Date()
        for o in old where o.isTrigger && !remaining.contains(o.oid) {
            pendingRemoved[o.oid] = o
            pendingRemovedAt[o.oid] = now
        }
        detectTriggeredOrdersByPrice()
    }

    /// Fallback for the "triggered" status update: a vanished trigger order whose
    /// trigger price has been reached is treated as triggered (rather than cancelled).
    private func detectTriggeredOrdersByPrice() {
        guard !pendingRemoved.isEmpty else { return }
        let now = Date()
        for (oid, o) in pendingRemoved {
            guard let at = pendingRemovedAt[oid], now.timeIntervalSince(at) < 20 else {
                pendingRemoved[oid] = nil
                pendingRemovedAt[oid] = nil
                continue
            }
            guard let p = price(o.coin), o.triggerPx > 0 else { continue }
            let tolerance = o.triggerPx * 0.0015
            let reached = o.triggersAbove ? p >= o.triggerPx - tolerance : p <= o.triggerPx + tolerance
            if reached { orderTriggered(o) }
        }
    }

    private func orderTriggered(_ o: OpenOrder) {
        pendingRemoved[o.oid] = nil
        pendingRemovedAt[o.oid] = nil
        guard !notifiedOids.contains(o.oid) else { return }
        notifiedOids.insert(o.oid)
        let symbol = Market.symbol(of: o.coin)
        let kind: EventKind = o.isTakeProfit ? .takeProfit : .stopLoss
        let label = o.isTakeProfit ? "Take profit" : (o.reduceOnly || o.isPositionTpsl ? "Stop loss" : "Stop order")
        recentTriggers[o.coin] = Date()
        fire(AppEvent(kind: kind, coin: o.coin,
                      title: "\(label) triggered · \(symbol)",
                      detail: "\(o.orderType) at \(fmtPrice(o.triggerPx))"))
    }

    // MARK: Demo account

    private var demoMode = false
    private var demoEntries: [String: (szi: Double, entry: Double)] = [:]

    private struct DemoPosition {
        let coin: String
        let long: Bool
        let notional: Double
        let entryOffset: Double     // entry relative to the first price seen
        let leverage: Int
        let takeProfit: Double      // distance from entry, as a fraction
        let stopLoss: Double
    }

    private static let demoWallet = "0x1234567890abcdef1234567890abcdef12345678"
    private static let demoPositions = [
        DemoPosition(coin: "BTC", long: true, notional: 42_000, entryOffset: -0.018, leverage: 20, takeProfit: 0.045, stopLoss: 0.022),
        DemoPosition(coin: "ETH", long: false, notional: 18_500, entryOffset: 0.012, leverage: 10, takeProfit: 0.05, stopLoss: 0.03),
        DemoPosition(coin: "HYPE", long: true, notional: 9_200, entryOffset: 0.009, leverage: 5, takeProfit: 0.08, stopLoss: 0.04),
    ]

    /// Swaps the account stream for a made-up account priced off live market data, so
    /// screenshots never show a real wallet. Used by `--snapshot <dir> --demo`.
    func enableDemo() {
        demoMode = true
        settings.wallet = AppStore.demoWallet
        streamConnected = true
        refreshDemo()
    }

    private func refreshDemo() {
        guard demoMode else { return }
        var fresh: [Position] = []
        var triggers: [OpenOrder] = []
        var oid: Int64 = 9_000
        for d in AppStore.demoPositions {
            guard let p = price(d.coin) else { continue }
            if demoEntries[d.coin] == nil {
                let entry = roundPrice(p * (1 + d.entryOffset))
                demoEntries[d.coin] = ((d.long ? 1 : -1) * d.notional / entry, entry)
            }
            guard let (szi, entry) = demoEntries[d.coin] else { continue }
            let side: Double = d.long ? 1 : -1
            let pnl = szi * (p - entry)
            let margin = abs(szi) * entry / Double(d.leverage)
            fresh.append(Position(coin: d.coin, szi: szi, entryPx: entry, positionValue: abs(szi) * p,
                                  unrealizedPnl: pnl, returnOnEquity: pnl / margin,
                                  liquidationPx: roundPrice(entry * (1 - side * 0.9 / Double(d.leverage))),
                                  marginUsed: abs(szi) * p / Double(d.leverage), leverage: d.leverage,
                                  leverageType: "cross", fundingSinceOpen: -d.notional * 0.0004))
            for (label, offset) in [("Take Profit Market", side * d.takeProfit), ("Stop Market", -side * d.stopLoss)] {
                oid += 1
                triggers.append(OpenOrder(oid: oid, coin: d.coin, side: d.long ? "A" : "B", limitPx: 0, sz: abs(szi),
                                          origSz: abs(szi), timestamp: 0, isTrigger: true,
                                          triggerPx: roundPrice(entry * (1 + offset)), triggerCondition: "",
                                          isPositionTpsl: true, reduceOnly: true, orderType: label))
            }
        }
        if let sol = price("SOL") {
            triggers.append(OpenOrder(oid: 9_100, coin: "SOL", side: "B", limitPx: roundPrice(sol * 0.96), sz: 40, origSz: 40,
                                      timestamp: 1, isTrigger: false, triggerPx: 0, triggerCondition: "",
                                      isPositionTpsl: false, reduceOnly: false, orderType: "Limit"))
        }
        fresh.sort { abs($0.positionValue) > abs($1.positionValue) }
        if fresh != positions { positions = fresh }
        if triggers != orders { orders = triggers }
        let used = fresh.reduce(0) { $0 + $1.marginUsed }
        let equity = 25_000 + totalUnrealizedPnl
        let summary = AccountSummary(accountValue: equity, marginUsed: used, withdrawable: max(0, equity - used),
                                     notional: fresh.reduce(0) { $0 + abs($1.positionValue) })
        if account != summary { account = summary }
        accountLoaded = !fresh.isEmpty
    }

    // MARK: Alerts

    func addAlert(coin: String, price: Double, direction: AlertDirection, sound: String?, repeats: Bool, note: String) {
        alerts.insert(PriceAlert(coin: coin, direction: direction, price: price, sound: sound, repeats: repeats, note: note), at: 0)
    }

    /// Alert created by clicking the chart: direction follows from where the price is now.
    func addAlertFromChart(coin: String, price raw: Double) {
        let target = roundPrice(raw)
        guard target > 0, let now = price(coin) else { return }
        addAlert(coin: coin, price: target, direction: target >= now ? .above : .below, sound: nil, repeats: false, note: "")
    }

    /// Alert line dragged to a new price on the chart.
    func moveAlert(_ id: UUID, to raw: Double) {
        let target = roundPrice(raw)
        guard target > 0, let i = alerts.firstIndex(where: { $0.id == id }) else { return }
        alerts[i].price = target
        if let now = price(alerts[i].coin) { alerts[i].direction = target >= now ? .above : .below }
        alerts[i].enabled = true
        alerts[i].armed = true
    }

    func deleteAlert(_ id: UUID) {
        alerts.removeAll { $0.id == id }
    }

    func setAlertEnabled(_ id: UUID, _ enabled: Bool) {
        guard let i = alerts.firstIndex(where: { $0.id == id }) else { return }
        alerts[i].enabled = enabled
        // Re-enabling while the level is already crossed must not fire immediately.
        if enabled, let p = price(alerts[i].coin) {
            alerts[i].armed = !isHit(alerts[i], price: p)
        }
    }

    private func isHit(_ a: PriceAlert, price p: Double) -> Bool {
        a.direction == .above ? p >= a.price : p <= a.price
    }

    private func evaluateAlerts() {
        guard !alerts.isEmpty else { return }
        var updated = alerts
        var fired: [PriceAlert] = []
        for i in updated.indices {
            guard updated[i].enabled, let p = mids[updated[i].coin] else { continue }
            let hit = isHit(updated[i], price: p)
            if hit && updated[i].armed {
                updated[i].lastTriggered = Date()
                if updated[i].repeats {
                    updated[i].armed = false
                } else {
                    updated[i].enabled = false
                }
                fired.append(updated[i])
            } else if !hit && !updated[i].armed {
                updated[i].armed = true
            }
        }
        if updated != alerts { alerts = updated }
        for a in fired {
            let symbol = Market.symbol(of: a.coin)
            let detail = a.note.isEmpty ? "Now \(fmtPrice(mids[a.coin]))" : "\(a.note) · now \(fmtPrice(mids[a.coin]))"
            fire(AppEvent(kind: .priceAlert, coin: a.coin,
                          title: "\(symbol) \(a.direction == .above ? "above" : "below") \(fmtPrice(a.price))",
                          detail: detail),
                 soundOverride: a.sound)
        }
    }

    // MARK: Events

    private func soundName(for kind: EventKind) -> String {
        switch kind {
        case .priceAlert: return settings.alertSound
        case .takeProfit: return settings.takeProfitSound
        case .stopLoss: return settings.stopLossSound
        case .positionOpened: return settings.positionOpenedSound
        case .positionClosed: return settings.positionClosedSound
        }
    }

    private func record(_ event: AppEvent) {
        events = Array(([event] + events).prefix(40))
    }

    private func fire(_ event: AppEvent, soundOverride: String? = nil) {
        record(event)
        let sound = soundOverride ?? soundName(for: event.kind)
        let urgent = event.kind == .priceAlert || event.kind == .stopLoss || event.kind == .takeProfit
        if demoMode {
            // Screenshots show the banner but stay silent.
            if urgent { activeAlarm = event }
            return
        }
        if urgent && settings.loopAlarm && !popoverVisible && !sound.isEmpty {
            activeAlarm = event
            SoundPlayer.shared.playLoop(sound, volume: settings.volume)
        } else {
            if urgent { activeAlarm = event }
            SoundPlayer.shared.play(sound, volume: settings.volume)
        }
        if settings.notifications {
            Notifier.shared.post(title: event.title, body: event.detail)
        }
    }

    func dismissAlarm() {
        SoundPlayer.shared.stopLoop()
        activeAlarm = nil
    }

    func silenceAlarm() {
        SoundPlayer.shared.stopLoop()
    }

    func clearEvents() { events = [] }

    func previewSound(_ name: String) {
        SoundPlayer.shared.play(name, volume: settings.volume)
    }

    // MARK: Persistence

    private static func load<T: Decodable>(_ type: T.Type, _ key: String, _ defaults: UserDefaults) -> T? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    private func persistSettings() { defaults.set(try? JSONEncoder().encode(settings), forKey: "settings") }
    private func persistAlerts() { defaults.set(try? JSONEncoder().encode(alerts), forKey: "alerts") }
    private func persistEvents() { defaults.set(try? JSONEncoder().encode(events), forKey: "events") }
}
