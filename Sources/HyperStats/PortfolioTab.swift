import SwiftUI

struct PortfolioTab: View {
    @EnvironmentObject var store: AppStore

    var body: some View {
        if !store.hasWallet {
            VStack {
                EmptyState(icon: "wallet.pass",
                           title: "Add your wallet address",
                           message: "HyperStats only needs your public address to show positions, stop losses and take profits. It is read-only — no keys, no signing.")
                Button("Open Settings") { store.tab = .settings }
                    .buttonStyle(AccentButtonStyle())
                    .padding(.top, 6)
                Spacer()
            }
            .padding(.horizontal, 14)
        } else if !store.accountLoaded {
            VStack(spacing: 10) {
                Spacer()
                ProgressView().controlSize(.small)
                Text("Loading account…").font(.system(size: 12)).foregroundStyle(Theme.dim)
                Spacer()
            }
        } else {
            ScrollView {
                VStack(spacing: 10) {
                    summary
                    SectionTitle(title: "Positions", trailing: store.positions.isEmpty ? nil : "\(store.positions.count) open")
                    if store.positions.isEmpty {
                        EmptyState(icon: "moon.zzz", title: "No open positions",
                                   message: "Positions you open on Hyperliquid show up here within a few seconds.")
                    } else {
                        ForEach(store.positions) { PositionCard(position: $0, tappable: true) }
                    }
                    let others = store.otherOrders
                    if !others.isEmpty {
                        SectionTitle(title: "Open orders", trailing: "\(others.count)")
                            .padding(.top, 4)
                        VStack(spacing: 0) {
                            ForEach(Array(others.enumerated()), id: \.element.id) { i, order in
                                if i > 0 { Divider().overlay(Theme.stroke) }
                                OrderRow(order: order)
                            }
                        }
                        .card(padding: 0)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 14)
            }
            .scrollIndicators(.never)
        }
    }

    private var summary: some View {
        let a = store.account ?? AccountSummary()
        let pnl = store.totalUnrealizedPnl
        return VStack(spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Perps equity").font(.system(size: 10.5)).foregroundStyle(Theme.faint)
                    Text(fmtUSD(a.accountValue)).numFont(22, .bold).foregroundStyle(Theme.text)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 3) {
                    Text("Unrealized PnL").font(.system(size: 10.5)).foregroundStyle(Theme.faint)
                    Text(fmtUSD(pnl, signed: true)).numFont(16, .bold).foregroundStyle(Theme.pnl(pnl))
                }
            }
            Divider().overlay(Theme.stroke)
            HStack {
                metric("Position value", fmtUSD(a.notional))
                Spacer()
                metric("Margin used", fmtUSD(a.marginUsed))
                Spacer()
                metric("Withdrawable", fmtUSD(a.withdrawable))
            }
        }
        .card()
    }

    private func metric(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.system(size: 10)).foregroundStyle(Theme.faint)
            Text(value).numFont(12, .semibold).foregroundStyle(Theme.text)
        }
    }
}

// MARK: - Position card

struct PositionCard: View {
    @EnvironmentObject var store: AppStore
    let position: Position
    let tappable: Bool
    @State private var hovering = false

    var body: some View {
        let p = position
        let mark = store.price(p.coin)
        let tpsl = store.tpslOrders(for: p)

        VStack(spacing: 10) {
            HStack(spacing: 10) {
                CoinIcon(coin: p.coin, size: 30)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 5) {
                        Text(Market.symbol(of: p.coin)).font(.system(size: 14, weight: .bold)).foregroundStyle(Theme.text)
                        Pill(text: p.isLong ? "LONG" : "SHORT", color: p.isLong ? Theme.up : Theme.down, filled: true)
                        Pill(text: "\(p.leverage)x \(p.leverageType)")
                    }
                    Text("\(fmtSize(p.szi)) \(Market.symbol(of: p.coin)) · \(fmtUSD(p.positionValue))")
                        .numFont(11).foregroundStyle(Theme.dim)
                        .lineLimit(1).minimumScaleFactor(0.8)
                }
                .layoutPriority(1)
                Spacer(minLength: 6)
                VStack(alignment: .trailing, spacing: 3) {
                    Text(fmtUSD(p.unrealizedPnl, signed: true)).numFont(15, .bold).foregroundStyle(Theme.pnl(p.unrealizedPnl))
                        .lineLimit(1).minimumScaleFactor(0.7)
                    Text(fmtPct(p.returnOnEquity)).numFont(11, .semibold).foregroundStyle(Theme.pnl(p.returnOnEquity))
                }
            }

            HStack {
                cell("Entry", fmtPrice(p.entryPx))
                Spacer()
                cell("Mark", fmtPrice(mark))
                Spacer()
                cell("Liq. price", p.liquidationPx.map { fmtPrice($0) } ?? "—", color: p.liquidationPx == nil ? Theme.text : Theme.warn)
                Spacer()
                cell("Margin", fmtUSD(p.marginUsed))
            }

            if tpsl.isEmpty {
                HStack(spacing: 5) {
                    Image(systemName: "exclamationmark.shield").font(.system(size: 10.5))
                    Text("No stop loss or take profit set").font(.system(size: 11))
                    Spacer()
                }
                .foregroundStyle(Theme.faint)
            } else {
                VStack(spacing: 5) {
                    ForEach(tpsl) { TpslRow(order: $0, position: p, mark: mark) }
                }
            }
        }
        .card()
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
            .strokeBorder(Theme.accent.opacity(tappable && hovering ? 0.35 : 0), lineWidth: 1))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture {
            guard tappable else { return }
            store.select(p.coin)
            store.tab = .markets
        }
        .help(tappable ? "Show chart" : "")
    }

    private func cell(_ label: String, _ value: String, color: Color = Theme.text) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.system(size: 10)).foregroundStyle(Theme.faint)
            Text(value).numFont(11.5, .semibold).foregroundStyle(color)
        }
    }
}

/// One stop-loss / take-profit line under a position.
private struct TpslRow: View {
    let order: OpenOrder
    let position: Position
    let mark: Double?

    var body: some View {
        let isTP = order.isTakeProfit
        let color = isTP ? Theme.up : Theme.down
        // Size 0 means "whole position" for position-level TP/SL.
        let size = order.sz > 0 ? min(order.sz, abs(position.szi)) : abs(position.szi)
        let estPnl = (order.triggerPx - position.entryPx) * size * (position.isLong ? 1 : -1)
        let distance = mark.flatMap { $0 > 0 ? (order.triggerPx - $0) / $0 : nil }

        HStack(spacing: 8) {
            Pill(text: isTP ? "TP" : "SL", color: color, filled: true)
            Text(fmtPrice(order.triggerPx)).numFont(12, .semibold).foregroundStyle(Theme.text)
            if let distance {
                Text(fmtPct(distance)).numFont(10.5).foregroundStyle(Theme.dim)
            }
            Spacer()
            if order.sz > 0 && order.sz < abs(position.szi) {
                Text(fmtSize(order.sz)).numFont(10.5).foregroundStyle(Theme.faint)
            }
            Text("est. \(fmtUSD(estPnl, signed: true))").numFont(11, .semibold).foregroundStyle(Theme.pnl(estPnl))
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(color.opacity(0.08)))
    }
}

// MARK: - Other open orders

private struct OrderRow: View {
    @EnvironmentObject var store: AppStore
    let order: OpenOrder

    var body: some View {
        let o = order
        let px = o.isTrigger ? o.triggerPx : o.limitPx
        let distance = store.price(o.coin).flatMap { $0 > 0 ? (px - $0) / $0 : nil }

        HStack(spacing: 9) {
            CoinIcon(coin: o.coin, size: 22)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text(Market.symbol(of: o.coin)).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(Theme.text)
                    Pill(text: o.isBuy ? "BUY" : "SELL", color: o.isBuy ? Theme.up : Theme.down)
                    if o.reduceOnly { Pill(text: "REDUCE") }
                }
                Text(o.orderType + (o.isTrigger && !o.triggerCondition.isEmpty && o.triggerCondition != "N/A" ? " · \(o.triggerCondition)" : ""))
                    .font(.system(size: 10.5)).foregroundStyle(Theme.faint).lineLimit(1)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(fmtPrice(px)).numFont(12, .semibold).foregroundStyle(Theme.text)
                Text((o.sz > 0 ? "\(fmtSize(o.sz))" : "full") + (distance.map { " · \(fmtPct($0))" } ?? ""))
                    .numFont(10.5).foregroundStyle(Theme.dim)
            }
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 8)
        .contentShape(Rectangle())
        .onTapGesture {
            store.select(o.coin)
            store.tab = .markets
        }
    }
}
