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
    private var lastText = ""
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
            button.imagePosition = .imageOnly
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

    /// Compact two-line layout: icon, then "SYM price" over the PnL (or 24h change).
    private func render() {
        guard let button = item.button else { return }
        let list = entries()
        if index >= list.count { index = 0 }
        let entry = list[index]
        currentEntry = entry

        let s = store.settings
        var top = ""
        var bottom = ""
        var bottomValue: Double?
        var icon: NSImage?
        var iconKey = ""

        switch entry {
        case .market(let coin):
            icon = IconCache.shared.menuBarIcon(for: coin)
            iconKey = coin + (IconCache.shared.images[coin] == nil ? "?" : "!")
            top = Market.symbol(of: coin)
            if s.showPrice, let p = store.price(coin) { top += " \(fmtPrice(p))" }
            if s.showPnl, let pos = store.position(coin) {
                bottom = fmtCompactSigned(pos.unrealizedPnl)
                bottomValue = pos.unrealizedPnl
            } else if s.showDayChange, let ch = store.dayChange(coin) {
                bottom = fmtPct(ch)
                bottomValue = ch
            }
        case .total:
            iconKey = "total"
            top = "Total PnL"
            bottom = fmtCompactSigned(store.totalUnrealizedPnl)
            bottomValue = store.totalUnrealizedPnl
        }
        if store.activeAlarm != nil { top = "🔔 " + top }

        let appearance = button.effectiveAppearance.name.rawValue
        let signature = [iconKey, top, bottom, appearance].joined(separator: "|")
        guard signature != lastSignature else { return }
        lastSignature = signature
        lastText = bottom.isEmpty ? top : "\(top) / \(bottom)"

        let isTotal = entry == .total
        let valueColor = bottomValue.map { NSColor($0 >= 0 ? Theme.up : Theme.down) } ?? NSColor.labelColor
        let height = NSStatusBar.system.thickness
        let iconSide: CGFloat = 16
        let gap: CGFloat = 5

        // One line gets normal menu bar type; two lines share the height in small type.
        let single = bottom.isEmpty
        let topFont = NSFont.monospacedDigitSystemFont(ofSize: single ? 12.5 : 9.5, weight: single ? .medium : .semibold)
        let bottomFont = NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .bold)
        let topSize = NSAttributedString(string: top, attributes: [.font: topFont]).size()
        let bottomSize = NSAttributedString(string: bottom, attributes: [.font: bottomFont]).size()
        let textWidth = ceil(max(topSize.width, bottomSize.width))
        let size = NSSize(width: iconSide + gap + textWidth + 1, height: height)

        let image = NSImage(size: size, flipped: false) { rect in
            let iconRect = NSRect(x: 0, y: (rect.height - iconSide) / 2, width: iconSide, height: iconSide)
            if isTotal {
                let cfg = NSImage.SymbolConfiguration(pointSize: 13, weight: .semibold)
                    .applying(NSImage.SymbolConfiguration(paletteColors: [.labelColor]))
                if let symbol = NSImage(systemSymbolName: "chart.pie.fill", accessibilityDescription: nil)?.withSymbolConfiguration(cfg) {
                    let ss = symbol.size
                    symbol.draw(in: NSRect(x: (iconSide - ss.width) / 2, y: (rect.height - ss.height) / 2, width: ss.width, height: ss.height))
                }
            } else {
                icon?.draw(in: iconRect)
            }
            let x = iconSide + gap
            if single {
                NSAttributedString(string: top, attributes: [.font: topFont, .foregroundColor: NSColor.labelColor])
                    .draw(at: NSPoint(x: x, y: (rect.height - topSize.height) / 2))
            } else {
                let overlap: CGFloat = 2.5
                let block = topSize.height + bottomSize.height - overlap
                let y0 = (rect.height - block) / 2
                NSAttributedString(string: bottom, attributes: [.font: bottomFont, .foregroundColor: valueColor])
                    .draw(at: NSPoint(x: x, y: y0))
                NSAttributedString(string: top, attributes: [.font: topFont, .foregroundColor: NSColor.labelColor.withAlphaComponent(0.85)])
                    .draw(at: NSPoint(x: x, y: y0 + bottomSize.height - overlap))
            }
            return true
        }
        image.isTemplate = false
        button.imagePosition = .imageOnly
        button.attributedTitle = NSAttributedString(string: "")
        button.image = image
        button.toolTip = "HyperStats · " + lastText
    }

    /// Used by the `--snapshot` developer mode: the item drawn on a dark and a light menu bar.
    func debugSnapshot() -> (title: String, png: Data?) {
        guard let image = item.button?.image else { return (lastText, nil) }
        let scale: CGFloat = 4
        let pad: CGFloat = 8
        let w = image.size.width + pad * 2, h = image.size.height
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(w * scale), pixelsHigh: Int(h * 2 * scale),
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return (lastText, nil) }
        rep.size = NSSize(width: w, height: h * 2)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        for (row, name) in [NSAppearance.Name.darkAqua, .aqua].enumerated() {
            NSAppearance(named: name)?.performAsCurrentDrawingAppearance {
                let band = NSRect(x: 0, y: CGFloat(1 - row) * h, width: w, height: h)
                (row == 0 ? NSColor(white: 0.13, alpha: 1) : NSColor(white: 0.92, alpha: 1)).setFill()
                band.fill()
                image.recache()
                image.draw(in: NSRect(x: pad, y: band.minY, width: image.size.width, height: h))
            }
        }
        NSGraphicsContext.restoreGraphicsState()
        return (lastText, rep.representation(using: .png, properties: [:]))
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
