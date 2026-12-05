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

        // Developer aid: `HyperStats --snapshot <dir> [--wallet 0x…]` renders every tab to PNG;
        // `--demo` uses a made-up account (this is how the README screenshots are made).
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--snapshot"), i + 1 < args.count {
            let wallet = args.firstIndex(of: "--wallet").flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil }
            Snapshotter.run(directory: args[i + 1], wallet: wallet, demo: args.contains("--demo"))
            return
        }

        store = AppStore()
        Notifier.shared.setUp()
        statusBar = StatusBarController(store: store)
        store.start()
        UpdateModel.shared.start(store: store)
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
    private let itemView = MenuBarItemView(frame: .zero)
    private var heldWidth: CGFloat = 0
    private var cancellables = Set<AnyCancellable>()

    init(store: AppStore) {
        self.store = store
        super.init()

        popover.behavior = .transient
        popover.animates = true
        popover.delegate = self
        popover.appearance = NSAppearance(named: .darkAqua)
        let host = NSHostingController(rootView: RootView().environmentObject(store).environmentObject(IconCache.shared).environmentObject(UpdateModel.shared))
        host.sizingOptions = []
        popover.contentViewController = host
        popover.contentSize = NSSize(width: Theme.popoverWidth, height: Theme.popoverHeight)

        if let button = item.button {
            button.target = self
            button.action = #selector(clicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.imagePosition = .imageOnly
            // The item is drawn by `itemView`; the button's own image is an empty placeholder
            // of the right width, which is what sizes the status item.
            itemView.frame = button.bounds
            itemView.autoresizingMask = [.width, .height]
            itemView.onWidthChange = { [weak button] width in
                let size = NSSize(width: max(1, width.rounded(.up)), height: NSStatusBar.system.thickness)
                if button?.image?.size != size { button?.image = NSImage(size: size, flipped: false) { _ in true } }
            }
            button.addSubview(itemView)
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
        // With no open positions, fall back to favorites so the item is never empty.
        if s.rotationSource != .positions || coins.isEmpty {
            let known = Set(store.markets.map(\.name))
            for f in s.favorites where !coins.contains(f) && (known.isEmpty || known.contains(f)) {
                coins.append(f)
            }
        }
        var out = coins.map(Entry.market)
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
            flip()
        } else {
            render()
        }
    }

    /// Flips the coin over to the entry `index` now points at.
    private func flip() {
        guard let next = current() else { return }
        fading = true
        commit(next)
        itemView.transition(to: next.face) { [weak self] in
            guard let self else { return }
            self.fading = false
            self.render()
        }
    }

    // MARK: Rendering

    private struct Rendered {
        var entry: Entry
        var face: BarFace
        var signature: String
        var text: String
    }

    /// The entry `index` points at, drawn: symbol and price on top, PnL (or 24h change) below.
    private func current() -> Rendered? {
        guard let button = item.button else { return nil }
        let list = entries()
        if index >= list.count { index = 0 }
        let entry = list[index]
        guard case .market(let coin) = entry else { return nil }

        var content = BarContent(context: store.barContext(for: coin))
        if store.activeAlarm != nil { content.prependBell() }

        let loaded = IconCache.shared.images[coin] != nil
        let appearance = button.effectiveAppearance.name.rawValue
        let signature = [coin + (loaded ? "!" : "?"), content.signature, appearance].joined(separator: "|")
        if signature == lastSignature, let face = itemView.face, face.width == slotWidth(for: list) {
            return Rendered(entry: entry, face: face, signature: signature, text: lastText)
        }
        let icon = IconCache.shared.menuBarIcon(for: coin)
        let height = NSStatusBar.system.thickness
        let face = BarFace(icon: icon,
                           text: MenuBarRenderer.image(icon: nil, content: content, height: height),
                           composite: MenuBarRenderer.image(icon: icon, content: content, height: height),
                           width: slotWidth(for: list))
        return Rendered(entry: entry, face: face, signature: signature, text: content.plainText)
    }

    /// One width for the whole rotation: wide enough for the widest market in it. It grows
    /// as soon as it has to and shrinks only when there is clearly room to spare, so a digit
    /// more or less in a price does not make the item twitch.
    private func slotWidth(for list: [Entry]) -> CGFloat {
        let height = NSStatusBar.system.thickness
        var widest: CGFloat = 0
        for case .market(let coin) in list {
            var content = BarContent(context: store.barContext(for: coin))
            if store.activeAlarm != nil { content.prependBell() }
            let icon = IconCache.shared.menuBarIcon(for: coin)
            widest = max(widest, MenuBarRenderer.image(icon: icon, content: content, height: height).size.width)
        }
        let wanted = (widest / 4).rounded(.up) * 4
        if wanted > heldWidth || wanted < heldWidth - 12 { heldWidth = wanted }
        return heldWidth
    }

    private func commit(_ rendered: Rendered) {
        currentEntry = rendered.entry
        lastSignature = rendered.signature
        lastText = rendered.text
        item.button?.toolTip = "HyperStats · " + rendered.text
    }

    /// Redraws the item if what it shows has changed. Does nothing while the coin is flipping.
    private func render() {
        guard !fading, let rendered = current() else { return }
        let changed = rendered.signature != lastSignature || itemView.face?.width != rendered.face.width
        commit(rendered)
        if changed { itemView.show(rendered.face) }
    }

    /// Used by the `--snapshot` developer mode: the item drawn on a dark and a light menu bar.
    func debugSnapshot() -> (title: String, png: Data?) {
        guard let image = itemView.face?.composite else { return (lastText, nil) }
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

    /// Used by the `--snapshot` developer mode: show the next entry now, without the animation.
    func debugAdvance() {
        let list = entries()
        guard list.count > 1, !fading else { return }
        index = (index + 1) % list.count
        lastSignature = ""
        render()
    }

    /// Used by the `--snapshot` developer mode: frames of the flip from the current entry to the next.
    func debugTransitionFrames(steps: Int = 8) -> [Data] {
        let list = entries()
        guard list.count > 1, !fading else { return [] }
        let saved = (index, lastSignature)
        index = (index + 1) % list.count
        lastSignature = ""
        let next = current()
        (index, lastSignature) = saved
        guard let next else { return [] }
        return (0...steps).compactMap { itemView.debugTransitionFrame(to: next.face, progress: CGFloat($0) / CGFloat(steps)) }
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
        if UpdateModel.shared.supported {
            let title = UpdateModel.shared.offered.map { "Install Update \($0.version)…" } ?? "Check for Updates…"
            let update = NSMenuItem(title: title, action: #selector(checkForUpdates), keyEquivalent: "")
            update.target = self
            menu.addItem(update)
        }
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit HyperStats", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        item.menu = menu
        item.button?.performClick(nil)
        item.menu = nil
    }

    /// Opens Settings, where the result shows up, and looks for a new version.
    @objc private func checkForUpdates() {
        UpdateModel.shared.revealInSettings = true
        store.tab = .settings
        if !popover.isShown { showPopover() }
        if UpdateModel.shared.offered == nil {
            Task { await UpdateModel.shared.check(manual: true) }
        }
    }

    @objc private func openHyperliquid() {
        if let url = URL(string: "https://app.hyperliquid.xyz/trade/\(store.settings.selectedCoin)") {
            NSWorkspace.shared.open(url)
        }
    }
}
