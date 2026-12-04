import SwiftUI

/// Left column of the window: account numbers, positions, watchlist and open orders.
/// Clicking a row shows that market's chart on the right.
struct Sidebar: View {
    @EnvironmentObject var store: AppStore

    var body: some View {
        ScrollView {
            VStack(spacing: 8) {
                if !store.hasWallet {
                    EmptyState(icon: "wallet.pass",
                               title: "Add your wallet address",
                               message: "Read-only. Your public address is all HyperStats needs to show positions, stop losses and take profits.")
                    Button("Open Settings") { store.tab = .settings }
                        .buttonStyle(AccentButtonStyle())
                } else if !store.accountLoaded {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text("Loading account…").font(.system(size: 12)).foregroundStyle(Theme.dim)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 18)
                    .card(padding: 0)
                } else {
                    account
                    SectionTitle(title: "Positions", trailing: store.positions.isEmpty ? nil : "\(store.positions.count) open")
                        .padding(.top, 2)
                    if store.positions.isEmpty {
                        Text("No open positions")
                            .font(.system(size: 12)).foregroundStyle(Theme.dim)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .card(padding: 0)
                    } else {
                        VStack(spacing: 2) {
                            ForEach(store.positions) { PositionRow(position: $0) }
                        }
                        .card(padding: 5)
                    }
                }

                SectionTitle(title: "Watchlist", trailing: "★")
                    .padding(.top, 2)
                if store.watchlist.isEmpty {
                    Text("Star a market to add it here.")
                        .font(.system(size: 11.5)).foregroundStyle(Theme.dim)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .card(padding: 0)
                } else {
                    VStack(spacing: 2) {
                        ForEach(store.watchlist, id: \.self) { WatchRow(coin: $0) }
                    }
                    .card(padding: 5)
                }
                Button {
                    store.picker = .chart
                } label: {
                    Label("Browse all markets", systemImage: "magnifyingglass")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(GhostButtonStyle())

                let others = store.otherOrders
                if store.hasWallet && !others.isEmpty {
                    SectionTitle(title: "Open orders", trailing: "\(others.count)")
                        .padding(.top, 2)
                    VStack(spacing: 0) {
                        ForEach(Array(others.enumerated()), id: \.element.id) { i, order in
                            if i > 0 { Divider().overlay(Theme.stroke) }
                            OrderRow(order: order)
                        }
                    }
                    .card(padding: 0)
                }
            }
            .padding(.bottom, 14)
        }
        .scrollIndicators(.never)
    }

    private var account: some View {
        let a = store.account ?? AccountSummary()
        return HStack {
            metric("Equity", fmtUSD(a.accountValue))
            Spacer()
            metric("Margin used", fmtUSD(a.marginUsed))
            Spacer()
            metric("Withdrawable", fmtUSD(a.withdrawable))
        }
        .card(padding: 10)
    }

    private func metric(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.system(size: 10)).foregroundStyle(Theme.faint)
            Text(value).numFont(11.5, .semibold).foregroundStyle(Theme.text).lineLimit(1).minimumScaleFactor(0.75)
        }
    }
}

/// Highlight shared by sidebar rows.
private struct RowBackground: ViewModifier {
    let selected: Bool
    @State private var hovering = false

    func body(content: Content) -> some View {
        content
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(selected ? Theme.accent.opacity(0.1) : (hovering ? Color.white.opacity(0.05) : .clear)))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(Theme.accent.opacity(selected ? 0.5 : 0), lineWidth: 1))
            .contentShape(Rectangle())
            .onHover { hovering = $0 }
    }
}

private struct PositionRow: View {
    @EnvironmentObject var store: AppStore
    let position: Position

    var body: some View {
        let p = position
        HStack(spacing: 9) {
            CoinIcon(coin: p.coin, size: 24)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text(Market.symbol(of: p.coin)).font(.system(size: 12.5, weight: .bold)).foregroundStyle(Theme.text)
                    Pill(text: "\(p.isLong ? "Long" : "Short") \(p.leverage)x", color: p.isLong ? Theme.up : Theme.down, filled: true)
                }
                Text("\(fmtSize(p.szi)) @ \(fmtPrice(p.entryPx))")
                    .numFont(10.5).foregroundStyle(Theme.faint).lineLimit(1).minimumScaleFactor(0.8)
            }
            Spacer(minLength: 4)
            VStack(alignment: .trailing, spacing: 2) {
                Text(fmtUSD(p.unrealizedPnl, signed: true)).numFont(12.5, .bold).foregroundStyle(Theme.pnl(p.unrealizedPnl))
                    .lineLimit(1).minimumScaleFactor(0.7)
                Text(fmtPct(p.returnOnEquity)).numFont(10.5).foregroundStyle(Theme.pnl(p.returnOnEquity))
            }
        }
        .modifier(RowBackground(selected: store.tab == .chart && store.settings.selectedCoin == p.coin))
        .onTapGesture {
            store.select(p.coin)
            store.tab = .chart
        }
    }
}

private struct WatchRow: View {
    @EnvironmentObject var store: AppStore
    let coin: String

    var body: some View {
        HStack(spacing: 9) {
            CoinIcon(coin: coin, size: 24)
            Text(Market.symbol(of: coin)).font(.system(size: 12.5, weight: .bold)).foregroundStyle(Theme.text).lineLimit(1)
            Spacer(minLength: 4)
            if let values = store.sparks[coin], values.count > 1 {
                Sparkline(values: values)
                    .frame(width: 54, height: 20)
            }
            VStack(alignment: .trailing, spacing: 2) {
                Text(fmtPrice(store.price(coin))).numFont(12, .semibold).foregroundStyle(Theme.text)
                if let ch = store.dayChange(coin) {
                    Text(fmtPct(ch)).numFont(10.5).foregroundStyle(Theme.pnl(ch))
                }
            }
            .frame(minWidth: 64, alignment: .trailing)
        }
        .modifier(RowBackground(selected: store.tab == .chart && store.settings.selectedCoin == coin))
        .onTapGesture {
            store.select(coin)
            store.tab = .chart
        }
    }
}

/// 24h price line, green when it ends above where it started.
struct Sparkline: View {
    let values: [Double]

    var body: some View {
        GeometryReader { geo in
            let lo = values.min() ?? 0, hi = values.max() ?? 1
            let span = max(hi - lo, 1e-12)
            Path { path in
                for (i, v) in values.enumerated() {
                    let x = geo.size.width * CGFloat(i) / CGFloat(max(values.count - 1, 1))
                    let y = 1 + (geo.size.height - 2) * CGFloat(1 - (v - lo) / span)
                    if i == 0 { path.move(to: CGPoint(x: x, y: y)) } else { path.addLine(to: CGPoint(x: x, y: y)) }
                }
            }
            .stroke((values.last ?? 0) >= (values.first ?? 0) ? Theme.up : Theme.down,
                    style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
        }
    }
}
