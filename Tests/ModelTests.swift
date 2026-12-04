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
    Expect.suite("Market names split into dex and symbol") {
        Expect.equal(Market.symbol(of: "BTC"), "BTC")
        Expect.equal(Market.dex(of: "BTC"), "")
        Expect.equal(Market.symbol(of: "xyz:NVDA"), "NVDA")
        Expect.equal(Market.dex(of: "xyz:NVDA"), "xyz")
    }

    Expect.suite("num reads strings and numbers") {
        Expect.close(num("1.5"), 1.5)
        Expect.close(num(NSNumber(value: 2)), 2)
        Expect.equal(num("abc"), nil)
        Expect.equal(num(nil), nil)
    }

    Expect.suite("Position parses a clearinghouse entry") {
        let raw = json("""
        {"type":"oneWay","position":{"coin":"ETH","szi":"-11.7155","entryPx":"1579.1","positionValue":"18240.0",
         "unrealizedPnl":"250.13","returnOnEquity":"0.1352","liquidationPx":"1721.2","marginUsed":"1824.0",
         "leverage":{"type":"isolated","value":10},"cumFunding":{"allTime":"3.1","sinceOpen":"-1.25"}}}
        """)
        let p = Position(json: raw)
        Expect.yes(p != nil, "position did not parse")
        Expect.equal(p?.coin, "ETH")
        Expect.equal(p?.isLong, false)
        Expect.close(p?.szi, -11.7155)
        Expect.close(p?.entryPx, 1579.1)
        Expect.close(p?.unrealizedPnl, 250.13)
        Expect.close(p?.liquidationPx, 1721.2)
        Expect.equal(p?.leverage, 10)
        Expect.equal(p?.leverageType, "isolated")
        Expect.close(p?.fundingSinceOpen, -1.25)
    }

    Expect.suite("Position skips empty and malformed entries") {
        Expect.yes(Position(json: json(#"{"position":{"coin":"BTC","szi":"0.0"}}"#)) == nil)
        Expect.yes(Position(json: json(#"{"position":{"szi":"1"}}"#)) == nil)
        Expect.yes(Position(json: [:]) == nil)
        let bare = Position(json: json(#"{"position":{"coin":"BTC","szi":"0.5"}}"#))
        Expect.equal(bare?.leverage, 1)
        Expect.equal(bare?.leverageType, "cross")
        Expect.equal(bare?.liquidationPx, nil)
        Expect.equal(bare?.isLong, true)
    }

    Expect.suite("OpenOrder parses limit and trigger orders") {
        let limit = OpenOrder(json: json(#"{"coin":"SOL","oid":77,"side":"B","limitPx":"60.4","sz":"40","origSz":"40","timestamp":1700000000000}"#))
        Expect.equal(limit?.oid, 77)
        Expect.equal(limit?.isBuy, true)
        Expect.equal(limit?.isTrigger, false)
        Expect.equal(limit?.orderType, "Limit")
        Expect.equal(limit?.isTakeProfit, false)
        Expect.equal(limit?.isStopLoss, false)

        let tp = OpenOrder(json: json("""
        {"coin":"BTC","oid":78,"side":"A","limitPx":"0","sz":"0.5","origSz":"0.5","isTrigger":true,"triggerPx":"50835",
         "triggerCondition":"Price above 50835","isPositionTpsl":true,"reduceOnly":true,"orderType":"Take Profit Market"}
        """))
        Expect.equal(tp?.isTakeProfit, true)
        Expect.equal(tp?.isStopLoss, false)
        Expect.close(tp?.triggerPx, 50_835)
        Expect.yes(OpenOrder(json: json(#"{"coin":"BTC"}"#)) == nil)
    }

    Expect.suite("trigger direction: stated condition wins, else inferred from side") {
        Expect.equal(triggerOrder(side: "A", type: "Stop Market", condition: "Price above 10").triggersAbove, true)
        Expect.equal(triggerOrder(side: "A", type: "Take Profit Market", condition: "Price below 10").triggersAbove, false)
        // Closing a long: TP sells on the way up, SL sells on the way down.
        Expect.equal(triggerOrder(side: "A", type: "Take Profit Market").triggersAbove, true)
        Expect.equal(triggerOrder(side: "A", type: "Stop Market").triggersAbove, false)
        // Closing a short: the mirror image.
        Expect.equal(triggerOrder(side: "B", type: "Take Profit Market").triggersAbove, false)
        Expect.equal(triggerOrder(side: "B", type: "Stop Market").triggersAbove, true)
    }

    Expect.suite("Candle parsing") {
        let c = Candle(json: json(#"{"t":1700000000000,"o":"10","h":"12","l":"9","c":"11","v":"5"}"#))
        Expect.close(c?.o, 10)
        Expect.close(c?.v, 5)
        Expect.equal(c?.isUp, true)
        Expect.equal(c?.date, Date(timeIntervalSince1970: 1_700_000_000))
        Expect.yes(Candle(json: json(#"{"t":1,"o":"10"}"#)) == nil)
    }

    Expect.suite("chart intervals") {
        Expect.equal(ChartInterval.allCases.map(\.rawValue), ["5m", "15m", "1h", "4h", "1d"])
        Expect.equal(ChartInterval.allCases.map(\.seconds), [300, 900, 3600, 14_400, 86_400])
    }

    Expect.suite("settings decode tolerantly") {
        let decoder = JSONDecoder()
        let old = try? decoder.decode(AppSettings.self, from: Data(#"{"wallet":"0xabc","favorites":["SOL"]}"#.utf8))
        Expect.equal(old?.wallet, "0xabc")
        Expect.equal(old?.favorites, ["SOL"])
        Expect.equal(old?.rotationInterval, AppSettings().rotationInterval)
        Expect.equal(old?.alertSound, AppSettings().alertSound)

        // A field with the wrong type falls back to its default instead of failing the whole decode.
        let odd = try? decoder.decode(AppSettings.self, from: Data(#"{"volume":"loud","chartInterval":"7m","loopAlarm":true}"#.utf8))
        Expect.equal(odd?.volume, AppSettings().volume)
        Expect.equal(odd?.chartInterval, AppSettings().chartInterval)
        Expect.equal(odd?.loopAlarm, true)

        var changed = AppSettings()
        changed.rotationSource = .both
        changed.chartInterval = .h4
        let data = (try? JSONEncoder().encode(changed)) ?? Data()
        Expect.equal(try? decoder.decode(AppSettings.self, from: data), changed)
    }
}
