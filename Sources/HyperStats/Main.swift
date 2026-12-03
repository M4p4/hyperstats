import AppKit
import Combine
import SwiftUI

@main
enum Main {
    @MainActor
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var store: AppStore!
    private var statusBar: StatusBarController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        installMainMenu()

        // Developer aid: `HyperStats --snapshot <dir> [--wallet 0x…]` renders every tab to PNG.
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--snapshot"), i + 1 < args.count {
            let wallet = args.firstIndex(of: "--wallet").flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil }
            Snapshotter.run(directory: args[i + 1], wallet: wallet)
            return
        }

        store = AppStore()
        Notifier.shared.setUp()
        statusBar = StatusBarController(store: store)
        store.start()
    }

    /// Accessory apps have no menu bar of their own, but text fields still route
    /// ⌘C/⌘V/⌘A through the main menu — so install an invisible one.
    private func installMainMenu() {
        let main = NSMenu()

        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "Quit HyperStats", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        main.addItem(appItem)

        let editItem = NSMenuItem()
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = edit
        main.addItem(editItem)

        NSApp.mainMenu = main
    }
}

// MARK: - Menu bar item

@MainActor
final class StatusBarController: NSObject, NSPopoverDelegate {
    private enum Entry: Equatable {
        case market(String)
        case total
    }

    private let store: AppStore
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let popover = NSPopover()
    private var timer: Timer?
    private var index = 0
    private var lastRotation = Date()
    private var lastSignature = ""
    private var currentEntry: Entry?
    private var fading = false
    private var cancellables = Set<AnyCancellable>()

    init(store: AppStore) {
        self.store = store
        super.init()

        popover.behavior = .transient
        popover.animates = true
        popover.delegate = self
        popover.appearance = NSAppearance(named: .darkAqua)
        let host = NSHostingController(rootView: RootView().environmentObject(store).environmentObject(IconCache.shared))
        host.sizingOptions = []
        popover.contentViewController = host
        popover.contentSize = NSSize(width: Theme.popoverWidth, height: Theme.popoverHeight)

        if let button = item.button {
            button.target = self
            button.action = #selector(clicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.imagePosition = .imageLeading
            button.imageHugsTitle = true
        }

        let t = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t

        // Redraw promptly when an icon finishes loading.
        IconCache.shared.$images
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.lastSignature = ""
                self?.render()
            }
            .store(in: &cancellables)

        render()
    }

    // MARK: Rotation

    private func entries() -> [Entry] {
        let s = store.settings
        var coins: [String] = []
        if s.rotationSource != .favorites {
            coins += store.positions.map(\.coin)
        }
        if s.rotationSource != .positions {
            let known = Set(store.markets.map(\.name))
            for f in s.favorites where !coins.contains(f) && (known.isEmpty || known.contains(f)) {
                coins.append(f)
            }
        }
        var out = coins.map(Entry.market)
        if s.includeTotalPnl && !store.positions.isEmpty { out.append(.total) }
        if out.isEmpty { out = [.market(s.selectedCoin)] }
        return out
    }

    private func tick() {
        let list = entries()
        let interval = max(2, store.settings.rotationInterval)
        if list.count > 1, Date().timeIntervalSince(lastRotation) >= interval, !fading {
            lastRotation = Date()
            // Keep position in the list stable even when entries come and go.
            if let current = currentEntry, let i = list.firstIndex(of: current) {
                index = (i + 1) % list.count
            } else {
                index = (index + 1) % list.count
            }
            crossfade()
        } else {
            render()
        }
    }

    private func crossfade() {
        guard let button = item.button else { return }
        fading = true
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.16
            button.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                self.render()
                NSAnimationContext.runAnimationGroup({ ctx in
                    ctx.duration = 0.2
                    button.animator().alphaValue = 1
                }, completionHandler: {
                    Task { @MainActor in self.fading = false }
                })
            }
        })
    }

    // MARK: Rendering

    private func render() {
        guard let button = item.button else { return }
        let list = entries()
        if index >= list.count { index = 0 }
        let entry = list[index]
        currentEntry = entry

        let font = NSFont.monospacedDigitSystemFont(ofSize: 12.5, weight: .medium)
        let base: [NSAttributedString.Key: Any] = [.font: font, .baselineOffset: 0.5]
        let up = NSColor(Theme.up)
        let down = NSColor(Theme.down)
        func colored(_ v: Double) -> [NSAttributedString.Key: Any] {
            var a = base
            a[.foregroundColor] = v >= 0 ? up : down
            return a
        }

        let title = NSMutableAttributedString()
        var image: NSImage?
        var iconKey = ""

        if store.activeAlarm != nil {
            title.append(NSAttributedString(string: "🔔 ", attributes: base))
        }

        switch entry {
        case .market(let coin):
            image = IconCache.shared.menuBarIcon(for: coin)
            iconKey = coin + (IconCache.shared.images[coin] == nil ? "?" : "!")
            title.append(NSAttributedString(string: " " + Market.symbol(of: coin), attributes: base))
            let s = store.settings
            if s.showPrice, let p = store.price(coin) {
                title.append(NSAttributedString(string: "  \(fmtPrice(p))", attributes: base))
            }
            if s.showPnl, let pos = store.position(coin) {
                title.append(NSAttributedString(string: "  \(fmtUSD(pos.unrealizedPnl, signed: true))", attributes: colored(pos.unrealizedPnl)))
            } else if s.showDayChange, let ch = store.dayChange(coin) {
                title.append(NSAttributedString(string: "  \(fmtPct(ch))", attributes: colored(ch)))
            }
        case .total:
            let cfg = NSImage.SymbolConfiguration(pointSize: 13, weight: .semibold)
            image = NSImage(systemSymbolName: "chart.pie.fill", accessibilityDescription: "Total PnL")?.withSymbolConfiguration(cfg)
            image?.isTemplate = true
            iconKey = "total"
            let pnl = store.totalUnrealizedPnl
            title.append(NSAttributedString(string: " PnL", attributes: base))
            title.append(NSAttributedString(string: "  \(fmtUSD(pnl, signed: true))", attributes: colored(pnl)))
        }

        let signature = iconKey + "|" + title.string + "|" + (store.activeAlarm == nil ? "" : "a")
        guard signature != lastSignature else { return }
        lastSignature = signature
        button.image = image
        button.attributedTitle = title
        button.toolTip = "HyperStats"
    }

    /// Used by the `--snapshot` developer mode.
    func debugSnapshot() -> (title: String, png: Data?) {
        guard let button = item.button else { return ("", nil) }
        button.layoutSubtreeIfNeeded()
        let rep = button.bitmapImageRepForCachingDisplay(in: button.bounds)
        if let rep { button.cacheDisplay(in: button.bounds, to: rep) }
        return (button.attributedTitle.string, rep?.representation(using: .png, properties: [:]))
    }

    // MARK: Popover

    @objc private func clicked(_ sender: Any?) {
        if NSApp.currentEvent?.type == .rightMouseUp || NSApp.currentEvent?.modifierFlags.contains(.control) == true {
            showMenu()
            return
        }
        if popover.isShown {
            popover.performClose(sender)
        } else {
            showPopover()
        }
    }

    private func showPopover() {
        guard let button = item.button else { return }
        store.silenceAlarm()
        store.popoverVisible = true
        NSApp.activate(ignoringOtherApps: true)
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
    }

    func popoverDidClose(_ notification: Notification) {
        store.popoverVisible = false
        store.picker = nil
    }

    private func showMenu() {
        let menu = NSMenu()
        let open = NSMenuItem(title: "Open Hyperliquid", action: #selector(openHyperliquid), keyEquivalent: "")
        open.target = self
        menu.addItem(open)
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit HyperStats", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        item.menu = menu
        item.button?.performClick(nil)
        item.menu = nil
    }

    @objc private func openHyperliquid() {
        if let url = URL(string: "https://app.hyperliquid.xyz/trade/\(store.settings.selectedCoin)") {
            NSWorkspace.shared.open(url)
        }
    }
}
