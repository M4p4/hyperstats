import Foundation

private func json(_ text: String) -> [String: Any] {
    (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [String: Any] ?? [:]
}

func triggerOrder(oid: Int64 = 1, coin: String = "BTC", side: String, type: String, trigger: Double = 100,
                  condition: String = "", reduceOnly: Bool = true, positionTpsl: Bool = true) -> OpenOrder {
    OpenOrder(oid: oid, coin: coin, side: side, limitPx: 0, sz: 1, origSz: 1, timestamp: 0, isTrigger: true,
              triggerPx: trigger, triggerCondition: condition, isPositionTpsl: positionTpsl,
              reduceOnly: reduceOnly, orderType: type)
}

@MainActor
func modelTests() {
    T.suite("Market names split into dex and symbol") {
        T.equal(Market.symbol(of: "BTC"), "BTC")
        T.equal(Market.dex(of: "BTC"), "")
        T.equal(Market.symbol(of: "xyz:NVDA"), "NVDA")
        T.equal(Market.dex(of: "xyz:NVDA"), "xyz")
    }

    T.suite("num reads strings and numbers") {
        T.close(num("1.5"), 1.5)
        T.close(num(NSNumber(value: 2)), 2)
        T.equal(num("abc"), nil)
        T.equal(num(nil), nil)
    }

    T.suite("Position parses a clearinghouse entry") {
        let raw = json("""
        {"type":"oneWay","position":{"coin":"ETH","szi":"-11.7155","entryPx":"1579.1","positionValue":"18240.0",
         "unrealizedPnl":"250.13","returnOnEquity":"0.1352","liquidationPx":"1721.2","marginUsed":"1824.0",
         "leverage":{"type":"isolated","value":10},"cumFunding":{"allTime":"3.1","sinceOpen":"-1.25"}}}
        """)
        let p = Position(json: raw)
        T.yes(p != nil, "position did not parse")
        T.equal(p?.coin, "ETH")
        T.equal(p?.isLong, false)
        T.close(p?.szi, -11.7155)
        T.close(p?.entryPx, 1579.1)
        T.close(p?.unrealizedPnl, 250.13)
        T.close(p?.liquidationPx, 1721.2)
        T.equal(p?.leverage, 10)
        T.equal(p?.leverageType, "isolated")
        T.close(p?.fundingSinceOpen, -1.25)
    }

    T.suite("Position skips empty and malformed entries") {
        T.yes(Position(json: json(#"{"position":{"coin":"BTC","szi":"0.0"}}"#)) == nil)
        T.yes(Position(json: json(#"{"position":{"szi":"1"}}"#)) == nil)
        T.yes(Position(json: [:]) == nil)
        let bare = Position(json: json(#"{"position":{"coin":"BTC","szi":"0.5"}}"#))
        T.equal(bare?.leverage, 1)
        T.equal(bare?.leverageType, "cross")
        T.equal(bare?.liquidationPx, nil)
        T.equal(bare?.isLong, true)
    }

    T.suite("OpenOrder parses limit and trigger orders") {
        let limit = OpenOrder(json: json(#"{"coin":"SOL","oid":77,"side":"B","limitPx":"60.4","sz":"40","origSz":"40","timestamp":1700000000000}"#))
        T.equal(limit?.oid, 77)
        T.equal(limit?.isBuy, true)
        T.equal(limit?.isTrigger, false)
        T.equal(limit?.orderType, "Limit")
        T.equal(limit?.isTakeProfit, false)
        T.equal(limit?.isStopLoss, false)

        let tp = OpenOrder(json: json("""
        {"coin":"BTC","oid":78,"side":"A","limitPx":"0","sz":"0.5","origSz":"0.5","isTrigger":true,"triggerPx":"50835",
         "triggerCondition":"Price above 50835","isPositionTpsl":true,"reduceOnly":true,"orderType":"Take Profit Market"}
        """))
        T.equal(tp?.isTakeProfit, true)
        T.equal(tp?.isStopLoss, false)
        T.close(tp?.triggerPx, 50_835)
        T.yes(OpenOrder(json: json(#"{"coin":"BTC"}"#)) == nil)
    }

    T.suite("trigger direction: stated condition wins, else inferred from side") {
        T.equal(triggerOrder(side: "A", type: "Stop Market", condition: "Price above 10").triggersAbove, true)
        T.equal(triggerOrder(side: "A", type: "Take Profit Market", condition: "Price below 10").triggersAbove, false)
        // Closing a long: TP sells on the way up, SL sells on the way down.
        T.equal(triggerOrder(side: "A", type: "Take Profit Market").triggersAbove, true)
        T.equal(triggerOrder(side: "A", type: "Stop Market").triggersAbove, false)
        // Closing a short: the mirror image.
        T.equal(triggerOrder(side: "B", type: "Take Profit Market").triggersAbove, false)
        T.equal(triggerOrder(side: "B", type: "Stop Market").triggersAbove, true)
    }

    T.suite("Candle parsing") {
        let c = Candle(json: json(#"{"t":1700000000000,"o":"10","h":"12","l":"9","c":"11","v":"5"}"#))
        T.close(c?.o, 10)
        T.close(c?.v, 5)
        T.equal(c?.isUp, true)
        T.equal(c?.date, Date(timeIntervalSince1970: 1_700_000_000))
        T.yes(Candle(json: json(#"{"t":1,"o":"10"}"#)) == nil)
    }

    T.suite("chart intervals") {
        T.equal(ChartInterval.allCases.map(\.rawValue), ["5m", "15m", "1h", "4h", "1d"])
        T.equal(ChartInterval.allCases.map(\.seconds), [300, 900, 3600, 14_400, 86_400])
    }

    T.suite("settings decode tolerantly") {
        let decoder = JSONDecoder()
        let old = try? decoder.decode(AppSettings.self, from: Data(#"{"wallet":"0xabc","favorites":["SOL"]}"#.utf8))
        T.equal(old?.wallet, "0xabc")
        T.equal(old?.favorites, ["SOL"])
        T.equal(old?.rotationInterval, AppSettings().rotationInterval)
        T.equal(old?.alertSound, AppSettings().alertSound)

        // A field with the wrong type falls back to its default instead of failing the whole decode.
        let odd = try? decoder.decode(AppSettings.self, from: Data(#"{"volume":"loud","chartInterval":"7m","loopAlarm":true}"#.utf8))
        T.equal(odd?.volume, AppSettings().volume)
        T.equal(odd?.chartInterval, AppSettings().chartInterval)
        T.equal(odd?.loopAlarm, true)

        var changed = AppSettings()
        changed.rotationSource = .both
        changed.chartInterval = .h4
        let data = (try? JSONEncoder().encode(changed)) ?? Data()
        T.equal(try? decoder.decode(AppSettings.self, from: data), changed)
    }
}
