import AppKit
import ServiceManagement
import UserNotifications

// MARK: - Sounds

@MainActor
final class SoundPlayer {
    static let shared = SoundPlayer()

    /// Names of every system/user alert sound installed on this Mac.
    static let available: [String] = {
        let dirs = [
            "/System/Library/Sounds",
            "/Library/Sounds",
            NSHomeDirectory() + "/Library/Sounds",
        ]
        var names = Set<String>()
        for dir in dirs {
            for file in (try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? [] {
                let url = URL(fileURLWithPath: file)
                if ["aiff", "aif", "wav", "caf", "mp3", "m4a"].contains(url.pathExtension.lowercased()) {
                    names.insert(url.deletingPathExtension().lastPathComponent)
                }
            }
        }
        return names.sorted()
    }()

    private var oneShots: [NSSound] = []
    private var looping: NSSound?
    private var loopStop: Task<Void, Never>?

    var isLooping: Bool { looping != nil }

    func play(_ name: String, volume: Double) {
        guard !name.isEmpty, let sound = (NSSound(named: name)?.copy() as? NSSound) else { return }
        sound.volume = Float(volume)
        oneShots.removeAll { !$0.isPlaying }
        oneShots.append(sound)
        sound.play()
    }

    /// Repeats the sound until `stopLoop()` is called (or `maxDuration` passes).
    func playLoop(_ name: String, volume: Double, maxDuration: Double = 60) {
        stopLoop()
        guard !name.isEmpty, let sound = (NSSound(named: name)?.copy() as? NSSound) else { return }
        sound.volume = Float(volume)
        sound.loops = true
        looping = sound
        sound.play()
        loopStop = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(maxDuration * 1_000_000_000))
            guard !Task.isCancelled else { return }
            self?.stopLoop()
        }
    }

    func stopLoop() {
        loopStop?.cancel()
        loopStop = nil
        looping?.stop()
        looping = nil
    }
}

// MARK: - Notifications

final class Notifier: NSObject, UNUserNotificationCenterDelegate {
    static let shared = Notifier()

    /// Notification Center needs a real app bundle; it is unavailable under `swift run`.
    static var available: Bool { Bundle.main.bundleURL.pathExtension == "app" && Bundle.main.bundleIdentifier != nil }

    func setUp() {
        guard Notifier.available else { return }
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        center.requestAuthorization(options: [.alert, .badge]) { _, _ in }
    }

    func post(title: String, body: String) {
        guard Notifier.available else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request) { _ in }
    }

    // Show banners even while the popover is open.
    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list])
    }
}

// MARK: - Launch at login

enum LoginItem {
    static var available: Bool { Notifier.available }

    static var isEnabled: Bool {
        guard available else { return false }
        return SMAppService.mainApp.status == .enabled
    }

    /// Returns an error message on failure.
    static func set(_ enabled: Bool) -> String? {
        guard available else { return "Only available when running the built HyperStats.app." }
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            return nil
        } catch {
            return error.localizedDescription
        }
    }
}

// MARK: - Coin icons

@MainActor
final class IconCache: ObservableObject {
    static let shared = IconCache()

    @Published private(set) var images: [String: NSImage] = [:]
    /// Coins whose icon is dark with a transparent background and needs a light disc behind it.
    private(set) var lightBackdrop = Set<String>()
    private var inflight = Set<String>()
    private var failedAt: [String: Date] = [:]
    private var placeholders: [String: NSImage] = [:]

    private let directory: URL = {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let dir = base.appendingPathComponent("HyperStats/icons", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    private let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 15
        c.httpMaximumConnectionsPerHost = 6
        return URLSession(configuration: c)
    }()

    /// The real icon if loaded, otherwise a generated placeholder (and a load is kicked off).
    func icon(for coin: String) -> NSImage {
        if let img = images[coin] { return img }
        load(coin)
        return placeholder(for: coin)
    }

    /// Hyperliquid hosts icons per coin; "kPEPE"-style thousand-lots share the base coin icon.
    private static func iconName(for coin: String) -> String {
        if !coin.contains(":"), coin.count > 1, coin.hasPrefix("k"),
           let second = coin.dropFirst().first, second.isUppercase {
            return String(coin.dropFirst())
        }
        return coin
    }

    private func fileURL(for coin: String) -> URL {
        let safe = coin.replacingOccurrences(of: ":", with: "_").replacingOccurrences(of: "/", with: "_")
        return directory.appendingPathComponent("\(safe).svg")
    }

    private func load(_ coin: String) {
        guard !inflight.contains(coin) else { return }
        if let failed = failedAt[coin], Date().timeIntervalSince(failed) < 600 { return }
        inflight.insert(coin)
        let file = fileURL(for: coin)
        let name = IconCache.iconName(for: coin)
        let session = self.session
        Task {
            let data: Data? = await Task.detached(priority: .utility) { () -> Data? in
                if let cached = try? Data(contentsOf: file), IconCache.looksLikeSVG(cached) { return cached }
                guard let encoded = name.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
                      let url = URL(string: "https://app.hyperliquid.xyz/coins/\(encoded).svg"),
                      let (data, resp) = try? await session.data(from: url),
                      (resp as? HTTPURLResponse)?.statusCode == 200,
                      IconCache.looksLikeSVG(data) else { return nil }
                try? data.write(to: file, options: .atomic)
                return data
            }.value
            inflight.remove(coin)
            if let data, let image = NSImage(data: data), image.isValid, image.size.width > 0 {
                if IconCache.isDarkOnTransparent(image) { lightBackdrop.insert(coin) }
                images[coin] = image
            } else {
                failedAt[coin] = Date()
            }
        }
    }

    /// The site answers unknown paths with its HTML shell, so sniff the payload.
    nonisolated private static func looksLikeSVG(_ data: Data) -> Bool {
        guard data.count > 20, data.count < 2_000_000,
              let head = String(data: data.prefix(600), encoding: .utf8)?.lowercased() else { return false }
        return head.contains("<svg") && !head.contains("<html")
    }

    /// Samples the icon to spot dark glyphs with no background of their own (ETH, NEAR, …),
    /// which would vanish on the dark UI.
    private static func isDarkOnTransparent(_ image: NSImage) -> Bool {
        let n = 24
        guard let ctx = CGContext(data: nil, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        image.draw(in: NSRect(x: 0, y: 0, width: n, height: n), from: .zero, operation: .sourceOver, fraction: 1)
        NSGraphicsContext.restoreGraphicsState()
        guard let raw = ctx.data else { return false }
        let px = raw.bindMemory(to: UInt8.self, capacity: n * n * 4)
        var inCircle = 0, opaque = 0
        var luminance = 0.0
        let r = Double(n) / 2
        for y in 0..<n {
            for x in 0..<n {
                let dx = Double(x) + 0.5 - r, dy = Double(y) + 0.5 - r
                guard dx * dx + dy * dy <= r * r else { continue }
                inCircle += 1
                let i = (y * n + x) * 4
                let a = Double(px[i + 3]) / 255
                guard a > 0.5 else { continue }
                opaque += 1
                luminance += (0.2126 * Double(px[i]) + 0.7152 * Double(px[i + 1]) + 0.0722 * Double(px[i + 2])) / 255 / a
            }
        }
        guard opaque > 0, inCircle > 0 else { return false }
        return luminance / Double(opaque) < 0.38 && Double(opaque) / Double(inCircle) < 0.9
    }

    func placeholder(for coin: String) -> NSImage {
        if let p = placeholders[coin] { return p }
        let symbol = Market.symbol(of: coin)
        let letter = String(symbol.first(where: { $0.isLetter || $0.isNumber }) ?? "?").uppercased()
        var hash: UInt64 = 5381
        for b in coin.utf8 { hash = hash &* 33 &+ UInt64(b) }
        let hue = CGFloat(hash % 360) / 360
        let top = NSColor(calibratedHue: hue, saturation: 0.55, brightness: 0.78, alpha: 1)
        let bottom = NSColor(calibratedHue: hue, saturation: 0.7, brightness: 0.5, alpha: 1)
        let size = NSSize(width: 64, height: 64)
        let image = NSImage(size: size, flipped: false) { rect in
            let path = NSBezierPath(ovalIn: rect)
            NSGradient(starting: top, ending: bottom)?.draw(in: path, angle: -90)
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 30, weight: .bold),
                .foregroundColor: NSColor.white,
            ]
            let text = NSAttributedString(string: letter, attributes: attrs)
            let ts = text.size()
            text.draw(at: NSPoint(x: rect.midX - ts.width / 2, y: rect.midY - ts.height / 2))
            return true
        }
        placeholders[coin] = image
        return image
    }

    /// Circular bitmap for the menu bar.
    func menuBarIcon(for coin: String, side: CGFloat = 16) -> NSImage {
        let source = icon(for: coin)
        let light = lightBackdrop.contains(coin)
        let size = NSSize(width: side, height: side)
        let image = NSImage(size: size, flipped: false) { rect in
            NSBezierPath(ovalIn: rect).addClip()
            NSGraphicsContext.current?.imageInterpolation = .high
            if light {
                NSColor(white: 0.93, alpha: 1).setFill()
                rect.fill()
            }
            source.draw(in: light ? rect.insetBy(dx: side * 0.12, dy: side * 0.12) : rect,
                        from: .zero, operation: .sourceOver, fraction: 1)
            return true
        }
        image.isTemplate = false
        return image
    }
}
