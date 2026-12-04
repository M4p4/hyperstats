import Foundation

func position(_ coin: String, size: Double = 1, pnl: Double = 0) -> Position {
    Position(coin: coin, szi: size, entryPx: 100, positionValue: abs(size) * 100, unrealizedPnl: pnl,
             returnOnEquity: 0, liquidationPx: nil, marginUsed: 10, leverage: 10, leverageType: "cross",
             fundingSinceOpen: 0)
}

@MainActor
func menuBarTests() {
    Expect.suite("menu bar shows PnL for a position") {
        let bar = BarContent(context: BarContext(coin: "BTC", price: 53_944, dayChange: 0.01, position: position("BTC", pnl: -16.87)))
        Expect.equal(bar.plainText, "BTC 53,944 / PnL -$16.87")
        Expect.equal(bar.bottom.last?.tint, .down)
        let winning = BarContent(context: BarContext(coin: "BTC", price: 53_944, dayChange: nil, position: position("BTC", pnl: 758)))
        Expect.equal(winning.plainText, "BTC 53,944 / PnL +$758")
        Expect.equal(winning.bottom.last?.tint, .up)
    }

    Expect.suite("menu bar shows the 24h change without a position") {
        let bar = BarContent(context: BarContext(coin: "xyz:NVDA", price: 139.38, dayChange: -0.0679, position: nil))
        Expect.equal(bar.plainText, "NVDA 139.38 / 24h -6.79%")
        Expect.equal(bar.bottom.last?.tint, .down)
    }

    Expect.suite("menu bar degrades gracefully before data arrives") {
        let bar = BarContent(context: BarContext(coin: "BTC", price: nil, dayChange: nil, position: nil))
        Expect.equal(bar.plainText, "BTC")
        Expect.yes(bar.bottom.isEmpty)
    }

    Expect.suite("menu bar signature changes with content and the alarm bell") {
        let ctx = BarContext(coin: "BTC", price: 100, dayChange: 0.01, position: nil)
        var a = BarContent(context: ctx)
        let b = BarContent(context: BarContext(coin: "BTC", price: 100, dayChange: -0.01, position: nil))
        Expect.equal(a.signature, BarContent(context: ctx).signature)
        Expect.yes(a.signature != b.signature)
        let before = a.signature
        a.prependBell()
        Expect.yes(a.signature != before)
        Expect.yes(a.plainText.hasPrefix("🔔"))
    }
}
