import AppKit
import SwiftUI

/// Developer aid: renders each tab of the popover to PNG files using live data,
/// without touching the user's saved settings. See `--snapshot` in Main.swift.
@MainActor
enum Snapshotter {
    private static var window: NSWindow?
    private static var store: AppStore?

    static func run(directory: String, wallet: String?) {
        let suite = "hyperstats.snapshot.\(ProcessInfo.processInfo.processIdentifier)"
        let defaults = UserDefaults(suiteName: suite) ?? .standard
        let store = AppStore(defaults: defaults)
        self.store = store
        if let wallet { store.setWallet(wallet) }
        store.popoverVisible = true
        store.start()

        let host = NSHostingView(rootView: RootView().environmentObject(store).environmentObject(IconCache.shared))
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
            store.tab = .portfolio
            await settle(1.5)
            shoot("3-portfolio")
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
            for (i, preset) in [BarPreset.sideAndLeverage, BarPreset.oneLine].enumerated() {
                store.settings.barPosition = preset.position
                store.settings.barNormal = preset.normal
                await settle(1.5)
                let snap = bar.debugSnapshot()
                print("preset[\(preset.name)] \(snap.title)")
                try? snap.png?.write(to: dir.appendingPathComponent("6-menubar-preset-\(i).png"))
                shoot("6-settings-preset-\(i)")
            }

            print("positions=\(store.positions.count) orders=\(store.orders.count) markets=\(store.markets.count) connected=\(store.streamConnected) icons=\(IconCache.shared.images.count)")
            defaults.removePersistentDomain(forName: suite)
            NSApp.terminate(nil)
        }
    }
}
