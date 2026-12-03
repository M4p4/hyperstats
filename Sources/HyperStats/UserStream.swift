import Foundation

/// WebSocket feed for one wallet: positions on every dex, open orders and order status updates.
/// Reconnects by itself with backoff and a staleness watchdog.
@MainActor
final class UserStream {
    var onMessage: ((_ channel: String, _ data: Any) -> Void)?
    var onConnectionChange: ((_ connected: Bool) -> Void)?

    private let session: URLSession = URLSession(configuration: .ephemeral)
    private var task: URLSessionWebSocketTask?
    private var user: String?
    private var generation = 0
    private var lastMessage = Date()
    private var backoff: Double = 1
    private var heartbeat: Timer?
    private var reconnectWork: Task<Void, Never>?
    private(set) var connected = false {
        didSet { if connected != oldValue { onConnectionChange?(connected) } }
    }

    func start(user: String?) {
        self.user = user?.lowercased()
        backoff = 1
        connect()
        if heartbeat == nil {
            let t = Timer(timeInterval: 15, repeats: true) { [weak self] _ in
                Task { @MainActor in self?.beat() }
            }
            RunLoop.main.add(t, forMode: .common)
            heartbeat = t
        }
    }

    private func connect() {
        generation += 1
        let gen = generation
        reconnectWork?.cancel()
        task?.cancel(with: .goingAway, reason: nil)
        task = nil
        connected = false
        guard let user else { return }

        let t = session.webSocketTask(with: HyperliquidAPI.wsURL)
        t.maximumMessageSize = 32 * 1024 * 1024
        task = t
        t.resume()
        lastMessage = Date()

        let subscriptions: [[String: Any]] = [
            ["type": "allDexsClearinghouseState", "user": user],
            ["type": "openOrders", "user": user, "dex": "ALL_DEXS"],
            ["type": "orderUpdates", "user": user],
        ]
        for sub in subscriptions {
            send(["method": "subscribe", "subscription": sub], on: t)
        }
        receive(on: t, gen: gen)
    }

    private func send(_ object: [String: Any], on t: URLSessionWebSocketTask) {
        guard let data = try? JSONSerialization.data(withJSONObject: object),
              let text = String(data: data, encoding: .utf8) else { return }
        t.send(.string(text)) { _ in }
    }

    private func receive(on t: URLSessionWebSocketTask, gen: Int) {
        t.receive { [weak self] result in
            Task { @MainActor in
                guard let self, gen == self.generation else { return }
                switch result {
                case .failure:
                    self.scheduleReconnect()
                case .success(let message):
                    self.lastMessage = Date()
                    self.backoff = 1
                    self.connected = true
                    switch message {
                    case .string(let s): self.handle(Data(s.utf8))
                    case .data(let d): self.handle(d)
                    @unknown default: break
                    }
                    self.receive(on: t, gen: gen)
                }
            }
        }
    }

    private func handle(_ data: Data) {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let channel = obj["channel"] as? String else { return }
        if channel == "pong" || channel == "subscriptionResponse" { return }
        if let payload = obj["data"] { onMessage?(channel, payload) }
    }

    private func scheduleReconnect() {
        connected = false
        task?.cancel(with: .goingAway, reason: nil)
        task = nil
        let delay = backoff
        backoff = min(backoff * 2, 30)
        reconnectWork?.cancel()
        reconnectWork = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            guard !Task.isCancelled else { return }
            self?.connect()
        }
    }

    private func beat() {
        guard user != nil else { return }
        guard let task else {
            // A reconnect is pending or was lost (e.g. after sleep) — make sure one is on the way.
            if reconnectWork == nil || reconnectWork?.isCancelled == true { connect() }
            return
        }
        if Date().timeIntervalSince(lastMessage) > 45 {
            backoff = 1
            connect()
        } else {
            send(["method": "ping"], on: task)
        }
    }
}
