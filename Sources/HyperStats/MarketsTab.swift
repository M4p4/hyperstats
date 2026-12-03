import Charts
import SwiftUI

// MARK: - Markets tab

struct MarketsTab: View {
    @EnvironmentObject var store: AppStore

    private var coin: String { store.settings.selectedCoin }

    var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                marketHeader
                statsRow
                chartCard
                if let position = store.position(coin) {
                    VStack(spacing: 6) {
                        SectionTitle(title: "Your position")
                        PositionCard(position: position, tappable: false)
                    }
                }
                HStack(spacing: 8) {
                    Button {
                        store.alertDraftCoin = coin
                        store.tab = .alerts
                    } label: {
                        Label("Set alert", systemImage: "bell.badge")
                    }
                    .buttonStyle(GhostButtonStyle(color: Theme.accent))

                    Button {
                        if let url = URL(string: "https://app.hyperliquid.xyz/trade/\(coin)") { NSWorkspace.shared.open(url) }
                    } label: {
                        Label("Trade on Hyperliquid", systemImage: "arrow.up.right")
                    }
                    .buttonStyle(GhostButtonStyle())
                    Spacer()
                }
            }
            .padding(.bottom, 14)
        }
        .scrollIndicators(.never)
    }

    private var marketHeader: some View {
        HStack(spacing: 10) {
            Button {
                store.picker = .chart
            } label: {
                HStack(spacing: 10) {
                    CoinIcon(coin: coin, size: 34)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 5) {
                            Text(Market.symbol(of: coin))
                                .font(.system(size: 17, weight: .bold))
                                .foregroundStyle(Theme.text)
                            Image(systemName: "chevron.down")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(Theme.dim)
                        }
                        HStack(spacing: 4) {
                            Pill(text: Market.dex(of: coin).isEmpty ? "PERP" : Market.dex(of: coin).uppercased())
                            if let m = store.market(coin) { Pill(text: "\(m.maxLeverage)x", color: Theme.accent) }
                        }
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Choose market")

            Spacer()

            VStack(alignment: .trailing, spacing: 3) {
                Text(fmtPrice(store.price(coin)))
                    .numFont(19, .bold)
                    .foregroundStyle(Theme.text)
                    .contentTransition(.numericText())
                if let ch = store.dayChange(coin) {
                    Text("\(fmtPct(ch)) 24h")
                        .numFont(11.5, .semibold)
                        .foregroundStyle(Theme.pnl(ch))
                } else {
                    Text("—").numFont(11.5).foregroundStyle(Theme.dim)
                }
            }

            Button {
                store.toggleFavorite(coin)
            } label: {
                Image(systemName: store.isFavorite(coin) ? "star.fill" : "star")
                    .font(.system(size: 14))
                    .foregroundStyle(store.isFavorite(coin) ? Theme.warn : Theme.faint)
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(store.isFavorite(coin) ? "Remove from favorites" : "Add to favorites (shown in the menu bar)")
        }
        .card()
    }

    private var statsRow: some View {
        let ctx = store.ctxs[coin]
        return HStack(spacing: 8) {
            Stat(label: "24h Volume", value: fmtCompactUSD(ctx?.dayNtlVlm))
            Stat(label: "Open Interest", value: fmtCompactUSD(ctx.map { $0.openInterest * (store.price(coin) ?? $0.markPx) }))
            Stat(label: "Funding / 1h", value: ctx.map { fmtPct($0.funding, decimals: 4) } ?? "—",
                 color: ctx.map { Theme.pnl($0.funding) } ?? Theme.text)
        }
    }

    private var chartCard: some View {
        VStack(spacing: 8) {
            HStack(spacing: 4) {
                ForEach(ChartInterval.allCases) { iv in
                    let selected = store.settings.chartInterval == iv
                    Button {
                        store.settings.chartInterval = iv
                    } label: {
                        Text(iv.rawValue)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(selected ? Theme.accent : Theme.dim)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(selected ? Theme.accent.opacity(0.15) : .clear))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                Spacer()
                if store.candlesLoading && !store.candles.isEmpty {
                    ProgressView().controlSize(.mini)
                }
            }
            CandleChart(coin: coin, plotWidth: 470)
                .frame(height: 300)
            Text("Click the chart to set an alert at that price. Drag an alert line to move it.")
                .font(.system(size: 10.5)).foregroundStyle(Theme.faint)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .card(padding: 10)
    }
}

private struct Stat: View {
    let label: String
    let value: String
    var color: Color = Theme.text

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label).font(.system(size: 10)).foregroundStyle(Theme.faint)
            Text(value).numFont(12.5, .semibold).foregroundStyle(color).lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: 9)
    }
}

// MARK: - Candle chart

private struct ChartLevel: Identifiable {
    let id: String
    let price: Double
    let label: String
    let color: Color
}

private let alertYellow = Color(red: 0.96, green: 0.84, blue: 0.28)

struct CandleChart: View {
    @EnvironmentObject var store: AppStore
    let coin: String
    var plotWidth: CGFloat = 330
    @State private var hovered: Candle?
    @State private var hoverY: CGFloat?                 // mouse position inside the plot
    @State private var dragY: [UUID: CGFloat] = [:]     // alert lines being dragged

    private var ready: Bool {
        store.candlesKey == "\(coin)|\(store.settings.chartInterval.rawValue)" && !store.candles.isEmpty
    }

    var body: some View {
        if ready {
            VStack(spacing: 4) {
                legend
                chart
            }
        } else {
            ZStack {
                if let error = store.candlesError {
                    VStack(spacing: 6) {
                        Image(systemName: "chart.line.downtrend.xyaxis").font(.system(size: 20)).foregroundStyle(Theme.faint)
                        Text(error).font(.system(size: 11.5)).foregroundStyle(Theme.dim).multilineTextAlignment(.center)
                    }
                } else {
                    ProgressView().controlSize(.small)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var legend: some View {
        let c = hovered ?? store.candles.last
        return HStack(spacing: 8) {
            if let c {
                let color = c.isUp ? Theme.up : Theme.down
                ohlc("O", c.o, color)
                ohlc("H", c.h, color)
                ohlc("L", c.l, color)
                ohlc("C", c.c, color)
                Spacer(minLength: 0)
                if hovered != nil {
                    Text(c.date.formatted(date: .abbreviated, time: .shortened))
                        .font(.system(size: 10)).foregroundStyle(Theme.faint).lineLimit(1)
                }
            }
        }
        .frame(height: 14)
    }

    private func ohlc(_ label: String, _ v: Double, _ color: Color) -> some View {
        HStack(spacing: 2) {
            Text(label).font(.system(size: 10)).foregroundStyle(Theme.faint)
            Text(fmtPrice(v)).numFont(10.5).foregroundStyle(color)
        }
        .fixedSize()
    }

    private var domain: ClosedRange<Double> {
        let lo = store.candles.map(\.l).min() ?? 0
        let hi = store.candles.map(\.h).max() ?? 1
        let span = max(hi - lo, abs(hi) * 0.001, 1e-9)
        return (lo - span * 0.06)...(hi + span * 0.06)
    }

    /// Entry, liquidation and TP/SL levels that fall inside the visible range.
    private var levels: [ChartLevel] {
        var out: [ChartLevel] = []
        if let p = store.position(coin) {
            out.append(ChartLevel(id: "entry", price: p.entryPx, label: "Entry", color: Theme.accent))
            if let liq = p.liquidationPx {
                out.append(ChartLevel(id: "liq", price: liq, label: "Liq", color: Theme.warn))
            }
            for o in store.tpslOrders(for: p) {
                out.append(ChartLevel(id: "o\(o.oid)", price: o.triggerPx,
                                      label: o.isTakeProfit ? "TP" : "SL",
                                      color: o.isTakeProfit ? Theme.up : Theme.down))
            }
        }
        let d = domain
        return out.filter { d.contains($0.price) }
    }

    private var chartAlerts: [PriceAlert] { store.alerts.filter { $0.enabled && $0.coin == coin } }

    private var chart: some View {
        let candles = store.candles
        let bodyWidth = max(1.5, Double(plotWidth) / Double(max(candles.count, 1)) * 0.62)
        let d = domain
        let minBody = (d.upperBound - d.lowerBound) * 0.0015

        return Chart {
            ForEach(candles) { c in
                let color = c.isUp ? Theme.up : Theme.down
                RuleMark(x: .value("Time", c.date), yStart: .value("Low", c.l), yEnd: .value("High", c.h))
                    .lineStyle(StrokeStyle(lineWidth: 1))
                    .foregroundStyle(color.opacity(0.9))
                RectangleMark(x: .value("Time", c.date),
                              yStart: .value("Open", min(c.o, c.c) - (abs(c.c - c.o) < minBody ? minBody / 2 : 0)),
                              yEnd: .value("Close", max(c.o, c.c) + (abs(c.c - c.o) < minBody ? minBody / 2 : 0)),
                              width: .fixed(bodyWidth))
                    .foregroundStyle(color)
            }
            ForEach(levels) { level in
                RuleMark(y: .value("Level", level.price))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                    .foregroundStyle(level.color.opacity(0.85))
                    .annotation(position: .top, alignment: .trailing, spacing: 1) {
                        Text("\(level.label) \(fmtPrice(level.price))")
                            .font(.system(size: 9, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(level.color)
                            .padding(.horizontal, 3)
                            .background(Theme.card.opacity(0.85))
                    }
            }
            if let last = candles.last {
                RuleMark(y: .value("Last", last.c))
                    .lineStyle(StrokeStyle(lineWidth: 0.7, dash: [2, 3]))
                    .foregroundStyle(Color.white.opacity(0.35))
            }
            if let h = hovered {
                RuleMark(x: .value("Hover", h.date))
                    .lineStyle(StrokeStyle(lineWidth: 0.7))
                    .foregroundStyle(Color.white.opacity(0.3))
            }
        }
        .chartYScale(domain: d)
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 5)) { _ in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5)).foregroundStyle(Color.white.opacity(0.05))
                AxisValueLabel().font(.system(size: 9)).foregroundStyle(Theme.faint)
            }
        }
        .chartYAxis {
            AxisMarks(position: .trailing, values: .automatic(desiredCount: 6)) { value in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5)).foregroundStyle(Color.white.opacity(0.05))
                AxisValueLabel {
                    if let v = value.as(Double.self) {
                        Text(fmtPrice(v)).font(.system(size: 9)).monospacedDigit().foregroundStyle(Theme.faint)
                    }
                }
            }
        }
        .chartOverlay { proxy in
            GeometryReader { geo in
                if let anchor = proxy.plotFrame {
                    let plot = geo[anchor]
                    interactionLayer(proxy: proxy, size: plot.size, candles: candles)
                        .frame(width: plot.width, height: plot.height, alignment: .topLeading)
                        .offset(x: plot.minX, y: plot.minY)
                }
            }
        }
    }

    /// Crosshair, click-to-create and draggable alert lines, in plot coordinates.
    private func interactionLayer(proxy: ChartProxy, size: CGSize, candles: [Candle]) -> some View {
        ZStack(alignment: .topLeading) {
            Rectangle()
                .fill(Color.clear)
                .contentShape(Rectangle())
                .onContinuousHover { phase in
                    switch phase {
                    case .active(let location):
                        hoverY = location.y
                        if let date: Date = proxy.value(atX: location.x) {
                            let t = date.timeIntervalSince1970 * 1000
                            hovered = candles.min { abs($0.t - t) < abs($1.t - t) }
                        }
                    case .ended:
                        hoverY = nil
                        hovered = nil
                    }
                }
                .gesture(SpatialTapGesture().onEnded { tap in
                    if let price: Double = proxy.value(atY: tap.location.y) {
                        store.addAlertFromChart(coin: coin, price: roundPrice(price))
                    }
                })

            if let y = hoverY, dragY.isEmpty, let price: Double = proxy.value(atY: y) {
                hLine(color: Color.white.opacity(0.55), dash: [3, 3])
                    .offset(y: y)
                    .allowsHitTesting(false)
                Text("＋ Alert at \(fmtPrice(roundPrice(price)))")
                    .font(.system(size: 10, weight: .semibold)).monospacedDigit()
                    .foregroundStyle(Theme.bg)
                    .padding(.horizontal, 6).padding(.vertical, 2.5)
                    .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Theme.accent))
                    .fixedSize()
                    .frame(width: size.width, alignment: .trailing)
                    .offset(y: min(max(y - 9, 0), size.height - 18))
                    .allowsHitTesting(false)
            }

            ForEach(chartAlerts) { alert in
                if let base = proxy.position(forY: alert.price) {
                    let y = dragY[alert.id] ?? base
                    if y >= 0 && y <= size.height {
                        let shown = dragY[alert.id].flatMap { proxy.value(atY: $0, as: Double.self) }.map(roundPrice) ?? alert.price
                        hLine(color: alertYellow, dash: [5, 3])
                            .offset(y: y)
                            .allowsHitTesting(false)
                        alertHandle(alert, price: shown)
                            .offset(x: 4, y: min(max(y - 9, 0), size.height - 18))
                            .gesture(DragGesture(minimumDistance: 2, coordinateSpace: .global)
                                .onChanged { drag in
                                    dragY[alert.id] = min(max(base + drag.translation.height, 0), size.height)
                                }
                                .onEnded { drag in
                                    let end = min(max(base + drag.translation.height, 0), size.height)
                                    if let price: Double = proxy.value(atY: end) {
                                        store.moveAlert(alert.id, to: roundPrice(price))
                                    }
                                    dragY[alert.id] = nil
                                })
                    }
                }
            }
        }
    }

    private func hLine(color: Color, dash: [CGFloat]) -> some View {
        GeometryReader { g in
            Path { p in
                p.move(to: .zero)
                p.addLine(to: CGPoint(x: g.size.width, y: 0))
            }
            .stroke(color, style: StrokeStyle(lineWidth: 1, dash: dash))
        }
        .frame(height: 1)
    }

    private func alertHandle(_ alert: PriceAlert, price: Double) -> some View {
        HStack(spacing: 4) {
            Image(systemName: "line.3.horizontal").font(.system(size: 7.5, weight: .bold))
            Text("Alert \(fmtPrice(price))").font(.system(size: 10, weight: .semibold)).monospacedDigit()
            Button {
                store.deleteAlert(alert.id)
            } label: {
                Image(systemName: "xmark").font(.system(size: 7.5, weight: .bold))
                    .frame(width: 12, height: 12).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Delete alert")
        }
        .foregroundStyle(Color(red: 0.1, green: 0.08, blue: 0))
        .padding(.leading, 5).padding(.trailing, 3).padding(.vertical, 2.5)
        .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(alertYellow))
        .fixedSize()
        .help("Drag to move this alert")
    }
}

// MARK: - Market picker (full-pane overlay)

struct MarketPicker: View {
    @EnvironmentObject var store: AppStore
    let target: PickerTarget
    @State private var query = ""
    @State private var filter = "all"
    @FocusState private var searchFocused: Bool

    private var dexes: [String] {
        var seen = Set<String>()
        return store.markets.map(\.dex).filter { !$0.isEmpty && seen.insert($0).inserted }.sorted()
    }

    private var results: [Market] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        return store.markets.filter { m in
            switch filter {
            case "all": break
            case "fav": if !store.isFavorite(m.name) { return false }
            case "core": if !m.dex.isEmpty { return false }
            default: if m.dex != filter { return false }
            }
            return q.isEmpty || m.name.lowercased().contains(q)
        }
    }

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                Text(target == .chart ? "Select market" : "Market for alert")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(Theme.text)
                Spacer()
                Button {
                    store.picker = nil
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(Theme.dim)
                        .frame(width: 24, height: 24)
                        .background(Circle().fill(Color.white.opacity(0.07)))
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.cancelAction)
            }

            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass").font(.system(size: 12)).foregroundStyle(Theme.faint)
                TextField("Search \(store.markets.count) markets", text: $query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                    .focused($searchFocused)
                    .onSubmit { if let first = results.first { pick(first.name) } }
                if !query.isEmpty {
                    Button { query = "" } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.faint)
                    }.buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.black.opacity(0.3)))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Theme.stroke, lineWidth: 1))

            ScrollView(.horizontal) {
                HStack(spacing: 5) {
                    chip("all", "All")
                    chip("fav", "★ Favorites")
                    chip("core", "Core")
                    ForEach(dexes, id: \.self) { chip($0, $0.uppercased()) }
                }
            }
            .scrollIndicators(.never)

            if !store.marketsLoaded {
                Spacer()
                if let error = store.marketError {
                    EmptyState(icon: "wifi.exclamationmark", title: "Can't reach Hyperliquid", message: error)
                } else {
                    ProgressView().controlSize(.small)
                }
                Spacer()
            } else if results.isEmpty {
                Spacer()
                Text(filter == "fav" && query.isEmpty ? "No favorites yet — tap ☆ on a market." : "No markets match.")
                    .font(.system(size: 12)).foregroundStyle(Theme.dim)
                Spacer()
            } else {
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(results) { m in
                            MarketRow(market: m, selected: m.name == store.settings.selectedCoin && target == .chart) { pick(m.name) }
                        }
                    }
                }
                .scrollIndicators(.never)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.bg)
        .onAppear { searchFocused = true }
    }

    private func pick(_ coin: String) {
        switch target {
        case .chart: store.select(coin)
        case .alert: store.alertDraftCoin = coin
        }
        store.picker = nil
    }

    private func chip(_ id: String, _ title: String) -> some View {
        let selected = filter == id
        return Button { filter = id } label: {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(selected ? Theme.bg : Theme.dim)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Capsule().fill(selected ? Theme.accent : Color.white.opacity(0.06)))
        }
        .buttonStyle(.plain)
    }
}

private struct MarketRow: View {
    @EnvironmentObject var store: AppStore
    let market: Market
    let selected: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 10) {
            CoinIcon(coin: market.name, size: 26)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text(market.symbol).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.text)
                    if !market.dex.isEmpty { Pill(text: market.dex.uppercased()) }
                    if store.position(market.name) != nil { Pill(text: "OPEN", color: Theme.accent) }
                }
                Text("Vol \(fmtCompactUSD(store.ctxs[market.name]?.dayNtlVlm)) · \(market.maxLeverage)x")
                    .font(.system(size: 10.5)).foregroundStyle(Theme.faint)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(fmtPrice(store.price(market.name))).numFont(12.5, .semibold).foregroundStyle(Theme.text)
                if let ch = store.dayChange(market.name) {
                    Text(fmtPct(ch)).numFont(10.5).foregroundStyle(Theme.pnl(ch))
                }
            }
            Button {
                store.toggleFavorite(market.name)
            } label: {
                Image(systemName: store.isFavorite(market.name) ? "star.fill" : "star")
                    .font(.system(size: 12))
                    .foregroundStyle(store.isFavorite(market.name) ? Theme.warn : Theme.faint)
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous)
            .fill(selected ? Theme.accent.opacity(0.12) : (hovering ? Color.white.opacity(0.05) : .clear)))
        .contentShape(Rectangle())
        .onTapGesture(perform: action)
        .onHover { hovering = $0 }
    }
}
