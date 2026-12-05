import SwiftUI

/// The window: header, then positions and watchlist on the left and the chart
/// (or Alerts / Settings) on the right.
struct RootView: View {
    @EnvironmentObject var store: AppStore
    @EnvironmentObject var updates: UpdateModel

    var body: some View {
        ZStack {
            Theme.bg.ignoresSafeArea()

            VStack(spacing: 0) {
                HeaderView()
                if let alarm = store.activeAlarm {
                    AlarmBanner(event: alarm)
                        .padding(.horizontal, 14)
                        .padding(.bottom, 10)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
                if let release = updates.offered {
                    UpdateBanner(release: release)
                        .padding(.horizontal, 14)
                        .padding(.bottom, 10)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
                HStack(alignment: .top, spacing: 12) {
                    Sidebar()
                        .frame(width: Theme.sidebarWidth)
                    Group {
                        switch store.tab {
                        case .chart: MarketsTab()
                        case .alerts: pane("Alerts") { AlertsTab() }
                        case .settings: pane("Settings") { SettingsTab() }
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .padding(.horizontal, 14)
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
        .animation(.easeOut(duration: 0.2), value: updates.offered)
    }

    /// Alerts and Settings replace the chart; this gives them a title and a way back.
    private func pane<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(spacing: 8) {
            HStack {
                Text(title).font(.system(size: 15, weight: .bold)).foregroundStyle(Theme.text)
                Spacer()
                Button {
                    store.tab = .chart
                } label: {
                    Label("Back to chart", systemImage: "chart.xyaxis.line")
                }
                .buttonStyle(GhostButtonStyle())
                .keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 2)
            content()
        }
    }
}

// MARK: - Header

private struct HeaderView: View {
    @EnvironmentObject var store: AppStore

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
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
            headerButton("bell.fill", tab: .alerts, badge: store.alerts.filter(\.enabled).count, help: "Alerts")
            headerButton("gearshape.fill", tab: .settings, badge: 0, help: "Settings")
        }
        .padding(.horizontal, 16)
        .padding(.top, 14)
        .padding(.bottom, 12)
    }

    private func headerButton(_ icon: String, tab: AppTab, badge: Int, help: String) -> some View {
        let active = store.tab == tab
        return Button {
            store.tab = active ? .chart : tab
        } label: {
            Image(systemName: icon)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(active ? Theme.bg : Theme.dim)
                .frame(width: 30, height: 30)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(active ? Theme.accent : Color.white.opacity(0.07)))
                .overlay(alignment: .topTrailing) {
                    if badge > 0 {
                        Text("\(badge)")
                            .font(.system(size: 9, weight: .bold)).monospacedDigit()
                            .foregroundStyle(Theme.bg)
                            .padding(.horizontal, 4).padding(.vertical, 1)
                            .background(Capsule().fill(Theme.warn))
                            .offset(x: 5, y: -5)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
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

/// Shown while a newer version is waiting to be installed.
private struct UpdateBanner: View {
    @EnvironmentObject var updates: UpdateModel
    let release: ReleaseInfo

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "arrow.down.circle.fill")
                .font(.system(size: 14))
                .foregroundStyle(Theme.accent)
            VStack(alignment: .leading, spacing: 1) {
                Text("HyperStats \(release.version.description) is available")
                    .font(.system(size: 12.5, weight: .semibold)).foregroundStyle(Theme.text)
                Text(detail).font(.system(size: 11)).foregroundStyle(failed ? Theme.warn : Theme.dim).lineLimit(2)
            }
            Spacer(minLength: 4)
            Button("What's new") { NSWorkspace.shared.open(release.pageURL) }
                .buttonStyle(GhostButtonStyle())
            if installing {
                ProgressView().controlSize(.small).padding(.horizontal, 6)
            } else {
                Button("Later") { updates.later() }
                    .buttonStyle(GhostButtonStyle())
                Button(failed ? "Try again" : "Install and relaunch") {
                    updates.retry()
                    Task { await updates.install() }
                }
                .buttonStyle(GhostButtonStyle(color: Theme.accent))
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.accent.opacity(0.10)))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.accent.opacity(0.30), lineWidth: 1))
    }

    private var installing: Bool {
        if case .installing = updates.state { return true }
        return false
    }

    private var failed: Bool {
        if case .failed = updates.state { return true }
        return false
    }

    private var detail: String {
        switch updates.state {
        case .installing: return "Downloading and installing…"
        case .failed(let message, _): return message
        default: return "You have \(updates.currentVersion)."
        }
    }
}
