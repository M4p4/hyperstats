import SwiftUI

struct RootView: View {
    @EnvironmentObject var store: AppStore

    var body: some View {
        ZStack {
            Theme.bg.ignoresSafeArea()

            VStack(spacing: 0) {
                HeaderView()
                if let alarm = store.activeAlarm {
                    AlarmBanner(event: alarm)
                        .padding(.horizontal, 14)
                        .padding(.bottom, 8)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
                TabBar()
                    .padding(.horizontal, 14)
                    .padding(.bottom, 10)

                Group {
                    switch store.tab {
                    case .markets: MarketsTab()
                    case .portfolio: PortfolioTab()
                    case .alerts: AlertsTab()
                    case .settings: SettingsTab()
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            if let target = store.picker {
                MarketPicker(target: target)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .zIndex(2)
            }
        }
        .frame(width: Theme.popoverWidth, height: Theme.popoverHeight)
        .preferredColorScheme(.dark)
        .tint(Theme.accent)
        .animation(.easeOut(duration: 0.18), value: store.picker != nil)
        .animation(.easeOut(duration: 0.2), value: store.activeAlarm)
    }
}

// MARK: - Header

private struct HeaderView: View {
    @EnvironmentObject var store: AppStore

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text("HyperStats")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(Theme.text)
                    StatusDot()
                }
                Text(subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.dim)
                    .lineLimit(1)
            }
            Spacer()
            if store.hasWallet {
                VStack(alignment: .trailing, spacing: 2) {
                    Text("UNREALIZED PNL")
                        .font(.system(size: 9.5, weight: .semibold))
                        .tracking(0.7)
                        .foregroundStyle(Theme.faint)
                    Text(store.accountLoaded ? fmtUSD(store.totalUnrealizedPnl, signed: true) : "—")
                        .numFont(19, .bold)
                        .foregroundStyle(store.accountLoaded ? Theme.pnl(store.totalUnrealizedPnl) : Theme.dim)
                        .contentTransition(.numericText())
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 14)
        .padding(.bottom, 12)
    }

    private var subtitle: String {
        guard store.hasWallet else { return "Hyperliquid at a glance" }
        if let a = store.account, store.accountLoaded {
            return "\(shortWallet(store.settings.wallet)) · Equity \(fmtUSD(a.accountValue))"
        }
        return "\(shortWallet(store.settings.wallet)) · connecting…"
    }
}

private struct StatusDot: View {
    @EnvironmentObject var store: AppStore

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: 6, height: 6)
            .shadow(color: color.opacity(0.8), radius: 3)
            .help(help)
    }

    private var pricesFresh: Bool {
        guard let t = store.lastPriceUpdate else { return false }
        return Date().timeIntervalSince(t) < 20
    }

    private var color: Color {
        if !pricesFresh { return Theme.down }
        if store.hasWallet && !store.streamConnected { return Theme.warn }
        return Theme.up
    }

    private var help: String {
        if !pricesFresh { return store.marketError ?? "Waiting for price data…" }
        if store.hasWallet && !store.streamConnected { return "Reconnecting to account stream…" }
        return "Live"
    }
}

private struct AlarmBanner: View {
    @EnvironmentObject var store: AppStore
    let event: AppEvent

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "bell.badge.fill")
                .font(.system(size: 14))
                .foregroundStyle(Theme.warn)
            VStack(alignment: .leading, spacing: 1) {
                Text(event.title).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(Theme.text)
                Text(event.detail).font(.system(size: 11)).foregroundStyle(Theme.dim).lineLimit(1)
            }
            Spacer(minLength: 4)
            Button("Dismiss") { store.dismissAlarm() }
                .buttonStyle(GhostButtonStyle(color: Theme.text))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.warn.opacity(0.13)))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.warn.opacity(0.35), lineWidth: 1))
    }
}

// MARK: - Tab bar

private struct TabBar: View {
    @EnvironmentObject var store: AppStore
    @Namespace private var ns

    var body: some View {
        HStack(spacing: 2) {
            tab(.markets, "Markets", "chart.xyaxis.line", badge: 0)
            tab(.portfolio, "Portfolio", "square.stack.3d.up.fill", badge: store.positions.count)
            tab(.alerts, "Alerts", "bell.fill", badge: store.alerts.filter(\.enabled).count)
            tab(.settings, "Settings", "gearshape.fill", badge: 0)
        }
        .padding(3)
        .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Theme.card))
        .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(Theme.stroke, lineWidth: 1))
    }

    private func tab(_ t: AppTab, _ title: String, _ icon: String, badge: Int) -> some View {
        let selected = store.tab == t
        return Button {
            withAnimation(.easeOut(duration: 0.18)) { store.tab = t }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: icon).font(.system(size: 10.5, weight: .semibold))
                Text(title).font(.system(size: 11.5, weight: .semibold))
                if badge > 0 {
                    Text("\(badge)")
                        .font(.system(size: 9.5, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(selected ? Theme.bg : Theme.accent)
                        .padding(.horizontal, 4.5)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(selected ? Theme.bg.opacity(0.0) : Theme.accent.opacity(0.16)))
                        .overlay(Capsule().strokeBorder(selected ? Theme.bg.opacity(0.45) : .clear, lineWidth: 1))
                }
            }
            .foregroundStyle(selected ? Theme.bg : Theme.dim)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 7)
            .background {
                if selected {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Theme.accent)
                        .matchedGeometryEffect(id: "tab", in: ns)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
