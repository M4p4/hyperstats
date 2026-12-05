import AppKit
import SwiftUI

/// Developer aid: renders each tab of the popover to PNG files using live data,
/// without touching the user's saved settings. See `--snapshot` in Main.swift.
/// With `--demo` it shows a made-up account instead of a wallet and writes the
/// frames used for the README (see Scripts/make-screenshots.sh).
@MainActor
enum Snapshotter {
    private static var window: NSWindow?
    private static var store: AppStore?

    static func run(directory: String, wallet: String?, demo: Bool = false) {
        let suite = "hyperstats.snapshot.\(ProcessInfo.processInfo.processIdentifier)"
        let defaults = UserDefaults(suiteName: suite) ?? .standard
        let store = AppStore(defaults: defaults)
        self.store = store
        if demo {
            store.settings.favorites = ["BTC", "ETH", "HYPE", "SOL", "xyz:NVDA", "xyz:SP500", "xyz:GOLD", "XRP"]
            store.settings.rotationInterval = 3600         // the tour steps through the markets itself
            store.enableDemo()
        } else if let wallet {
            store.setWallet(wallet)
        }
        store.popoverVisible = true
        store.start()

        let host = NSHostingView(rootView: RootView().environmentObject(store).environmentObject(IconCache.shared).environmentObject(UpdateModel.shared))
        let size = NSSize(width: Theme.popoverWidth, height: Theme.popoverHeight)
        let window = NSWindow(contentRect: NSRect(origin: NSPoint(x: -4000, y: -4000), size: size),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: .darkAqua)
        window.contentView = host
        window.orderFrontRegardless()
        self.window = window

        let dir = URL(fileURLWithPath: directory, isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        Task {
            @MainActor func settle(_ seconds: Double) async { try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000)) }
            @MainActor func shoot(_ name: String) {
                host.layoutSubtreeIfNeeded()
                guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
                host.cacheDisplay(in: host.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: dir.appendingPathComponent("\(name).png"))
            }

            await settle(9)
            let bar = StatusBarController(store: store)
            // Frames of the coin flip between the first two markets in the rotation.
            await settle(1.5)
            for (i, frame) in bar.debugTransitionFrames().enumerated() {
                try? frame.write(to: dir.appendingPathComponent("transition-\(i).png"))
            }
            if demo {
                await demoTour(store: store, bar: bar, dir: dir, settle: settle, shoot: shoot)
                defaults.removePersistentDomain(forName: suite)
                NSApp.terminate(nil)
                return
            }
            for i in 0..<6 {
                await settle(i == 0 ? 1.5 : 2.6)
                let snap = bar.debugSnapshot()
                print("menubar[\(i)] \(snap.title)")
                try? snap.png?.write(to: dir.appendingPathComponent("0-menubar-\(i).png"))
            }
            if let first = store.positions.first { store.select(first.coin) }
            await settle(4)
            shoot("1-markets")
            store.picker = .chart
            await settle(3)
            shoot("2-picker")
            store.picker = nil
            // Alerts drawn on the chart: one from a click-equivalent, then moved like a drag.
            if let p = store.price(store.settings.selectedCoin) {
                store.addAlertFromChart(coin: store.settings.selectedCoin, price: p * 1.01)
                await settle(1)
                shoot("3-chart-alert")
                if let id = store.alerts.first?.id { store.moveAlert(id, to: p * 0.99) }
                await settle(1)
                shoot("3b-chart-alert-moved")
                print("chartAlert=\(store.alerts.first.map { "\($0.direction) \($0.price)" } ?? "none")")
            }
            store.tab = .alerts
            if let p = store.price("BTC") {
                store.addAlert(coin: "BTC", price: (p * 1.02).rounded(), direction: .above, sound: nil, repeats: false, note: "Breakout")
                store.addAlert(coin: "ETH", price: ((store.price("ETH") ?? 1000) * 0.95).rounded(), direction: .below, sound: "Submarine", repeats: true, note: "")
            }
            await settle(1.5)
            shoot("4-alerts")
            // An alert whose level is already crossed must fire on the next price update.
            if let p = store.price("SOL") {
                store.addAlert(coin: "SOL", price: p * 0.99, direction: .above, sound: nil, repeats: false, note: "self-test")
            }
            await settle(5)
            shoot("4b-alert-fired")
            print("events=\(store.events.map(\.title)) alarm=\(store.activeAlarm?.title ?? "none") solAlertEnabled=\(store.alerts.first { $0.coin == "SOL" }?.enabled ?? true)")
            store.tab = .settings
            await settle(1.5)
            shoot("5-settings")

            print("positions=\(store.positions.count) orders=\(store.orders.count) markets=\(store.markets.count) connected=\(store.streamConnected) icons=\(IconCache.shared.images.count)")
            defaults.removePersistentDomain(forName: suite)
            NSApp.terminate(nil)
        }
    }

    /// The README walkthrough: menu bar rotation, then the window feature by feature.
    private static func demoTour(store: AppStore, bar: StatusBarController, dir: URL,
                                 settle: (Double) async -> Void, shoot: (String) -> Void) async {
        // Each market at rest, and the coin flip from it to the next one (flip-<market>-<frame>).
        for i in 0..<3 {
            await settle(0.8)
            try? bar.debugSnapshot().png?.write(to: dir.appendingPathComponent("menubar-\(i).png"))
            for (k, frame) in bar.debugTransitionFrames().enumerated() {
                try? frame.write(to: dir.appendingPathComponent("flip-\(i)-\(k).png"))
            }
            bar.debugAdvance()
        }

        let now = Date()
        store.events = [
            AppEvent(date: now.addingTimeInterval(-900), kind: .takeProfit, coin: "SOL",
                     title: "Take profit triggered · SOL", detail: "Take Profit Market at \(fmtPrice(store.price("SOL").map { roundPrice($0 * 1.004) }))"),
            AppEvent(date: now.addingTimeInterval(-5400), kind: .positionOpened, coin: "HYPE",
                     title: "Opened HYPE long", detail: store.position("HYPE").map { "\(fmtSize($0.szi)) @ \(fmtPrice($0.entryPx)) · \($0.leverage)x" } ?? ""),
            AppEvent(date: now.addingTimeInterval(-9000), kind: .priceAlert, coin: "ETH",
                     title: "ETH below \(fmtPrice(store.price("ETH").map { roundPrice($0 * 1.015) }))", detail: "Short entry"),
        ]

        func show(_ coin: String, _ interval: ChartInterval, as name: String) async {
            store.select(coin)
            store.settings.chartInterval = interval
            await settle(4)
            shoot(name)
        }
        await show("BTC", .m15, as: "window-1-btc")
        await show("ETH", .h1, as: "window-2-eth")
        await show("xyz:NVDA", .h4, as: "window-3-watchlist")

        store.picker = .chart
        await settle(3)
        shoot("window-4-markets")
        store.picker = nil

        await show("BTC", .m15, as: "window-5-chart")
        if let p = store.price("BTC") {
            store.addAlertFromChart(coin: "BTC", price: p * 1.012)
            await settle(1)
            shoot("window-6-alert")
            if let id = store.alerts.first?.id { store.moveAlert(id, to: p * 0.991) }
            await settle(1)
            shoot("window-7-alert-moved")
        }

        if let p = store.price("ETH") {
            store.addAlert(coin: "ETH", price: roundPrice(p * 0.95), direction: .below, sound: "Submarine", repeats: true, note: "Add to short")
        }
        if let p = store.price("xyz:NVDA") {
            store.addAlert(coin: "xyz:NVDA", price: roundPrice(p * 1.03), direction: .above, sound: nil, repeats: false, note: "Breakout")
        }
        store.tab = .alerts
        await settle(1.5)
        shoot("window-8-alerts")

        // An alert whose level is already crossed fires on the next price update.
        store.tab = .chart
        if let p = store.price("SOL") {
            store.addAlert(coin: "SOL", price: roundPrice(p * 0.995), direction: .above, sound: nil, repeats: false, note: "Resistance")
        }
        await settle(5)
        shoot("window-9-alarm")
        try? bar.debugSnapshot().png?.write(to: dir.appendingPathComponent("menubar-alarm.png"))
        store.dismissAlarm()

        store.settings.rotationInterval = AppSettings().rotationInterval
        store.tab = .settings
        await settle(1.5)
        shoot("window-10-settings")

        // A new version waiting: the banner, and the Updates section of Settings.
        UpdateModel.shared.debugOffer(version: "2.0.0")
        await settle(0.6)
        UpdateModel.shared.revealInSettings = true
        await settle(1.5)
        shoot("window-11-update")
    }
}
