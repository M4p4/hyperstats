import Foundation

/// Read-only client for Hyperliquid's public info endpoint. No keys, no signing.
enum HyperliquidAPI {
    static let infoURL = URL(string: "https://api.hyperliquid.xyz/info")!
    static let wsURL = URL(string: "wss://api.hyperliquid.xyz/ws")!

    struct APIError: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    private static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 15
        c.timeoutIntervalForResource = 25
        c.waitsForConnectivity = false
        return URLSession(configuration: c)
    }()

    static func info(_ body: [String: Any]) async throws -> Any {
        var req = URLRequest(url: infoURL)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, resp) = try await session.data(for: req)
        guard let http = resp as? HTTPURLResponse else { throw APIError(message: "No response") }
        guard http.statusCode == 200 else {
            throw APIError(message: http.statusCode == 429 ? "Rate limited by Hyperliquid" : "Hyperliquid API error \(http.statusCode)")
        }
        return try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
    }

    /// Names of builder-deployed perp dexes (the core dex is "" and not included).
    static func perpDexNames() async throws -> [String] {
        guard let arr = try await info(["type": "perpDexs"]) as? [Any] else { return [] }
        return arr.compactMap { ($0 as? [String: Any])?["name"] as? String }
    }

    /// Universe + live contexts for one dex ("" = core).
    static func marketsAndCtxs(dex: String) async throws -> (markets: [Market], ctxs: [String: AssetCtx]) {
        var body: [String: Any] = ["type": "metaAndAssetCtxs"]
        if !dex.isEmpty { body["dex"] = dex }
        guard let arr = try await info(body) as? [Any], arr.count >= 2,
              let meta = arr[0] as? [String: Any],
              let universe = meta["universe"] as? [[String: Any]],
              let rawCtxs = arr[1] as? [Any] else {
            throw APIError(message: "Unexpected market data format")
        }
        var markets: [Market] = []
        var ctxs: [String: AssetCtx] = [:]
        for (i, u) in universe.enumerated() {
            guard let name = u["name"] as? String, (u["isDelisted"] as? Bool) != true else { continue }
            markets.append(Market(
                name: name,
                dex: dex,
                szDecimals: Int(num(u["szDecimals"]) ?? 0),
                maxLeverage: Int(num(u["maxLeverage"]) ?? 1)
            ))
            if i < rawCtxs.count, let c = rawCtxs[i] as? [String: Any], let mark = num(c["markPx"]) {
                ctxs[name] = AssetCtx(
                    markPx: mark,
                    prevDayPx: num(c["prevDayPx"]) ?? mark,
                    funding: num(c["funding"]) ?? 0,
                    dayNtlVlm: num(c["dayNtlVlm"]) ?? 0,
                    openInterest: num(c["openInterest"]) ?? 0
                )
            }
        }
        return (markets, ctxs)
    }

    /// Mid prices for every perp on every dex, keyed by API coin name.
    static func allMids() async throws -> [String: Double] {
        guard let dict = try await info(["type": "allMids", "dex": "ALL_DEXS"]) as? [String: Any] else {
            throw APIError(message: "Unexpected price data format")
        }
        var out: [String: Double] = [:]
        out.reserveCapacity(dict.count)
        for (k, v) in dict {
            // Skip spot ("@12") and outcome ("#123") markets.
            if k.hasPrefix("@") || k.hasPrefix("#") { continue }
            if let d = num(v) { out[k] = d }
        }
        return out
    }

    static func candles(coin: String, interval: ChartInterval, count: Int) async throws -> [Candle] {
        let now = Date().timeIntervalSince1970 * 1000
        let start = now - Double(count) * interval.seconds * 1000
        let req: [String: Any] = [
            "coin": coin,
            "interval": interval.rawValue,
            "startTime": Int64(start),
            "endTime": Int64(now),
        ]
        guard let arr = try await info(["type": "candleSnapshot", "req": req]) as? [[String: Any]] else {
            throw APIError(message: "Unexpected candle data format")
        }
        return arr.compactMap(Candle.init(json:)).sorted { $0.t < $1.t }
    }
}
