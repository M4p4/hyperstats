import Foundation

func position(_ coin: String, size: Double = 1, pnl: Double = 0) -> Position {
    Position(coin: coin, szi: size, entryPx: 100, positionValue: abs(size) * 100, unrealizedPnl: pnl,
             returnOnEquity: 0, liquidationPx: nil, marginUsed: 10, leverage: 10, leverageType: "cross",
             fundingSinceOpen: 0)
}

@MainActor
func menuBarTests() {
    T.suite("menu bar shows PnL for a position") {
        let bar = BarContent(context: BarContext(coin: "BTC", price: 53_944, dayChange: 0.01, position: position("BTC", pnl: -16.87)))
        T.equal(bar.plainText, "BTC 53,944 / PnL -$16.87")
        T.equal(bar.bottom.last?.tint, .down)
        let winning = BarContent(context: BarContext(coin: "BTC", price: 53_944, dayChange: nil, position: position("BTC", pnl: 758)))
        T.equal(winning.plainText, "BTC 53,944 / PnL +$758")
        T.equal(winning.bottom.last?.tint, .up)
    }

    T.suite("menu bar shows the 24h change without a position") {
        let bar = BarContent(context: BarContext(coin: "xyz:NVDA", price: 139.38, dayChange: -0.0679, position: nil))
        T.equal(bar.plainText, "NVDA 139.38 / 24h -6.79%")
        T.equal(bar.bottom.last?.tint, .down)
    }

    T.suite("menu bar degrades gracefully before data arrives") {
        let bar = BarContent(context: BarContext(coin: "BTC", price: nil, dayChange: nil, position: nil))
        T.equal(bar.plainText, "BTC")
        T.yes(bar.bottom.isEmpty)
    }

    T.suite("menu bar signature changes with content and the alarm bell") {
        let ctx = BarContext(coin: "BTC", price: 100, dayChange: 0.01, position: nil)
        var a = BarContent(context: ctx)
        let b = BarContent(context: BarContext(coin: "BTC", price: 100, dayChange: -0.01, position: nil))
        T.equal(a.signature, BarContent(context: ctx).signature)
        T.yes(a.signature != b.signature)
        let before = a.signature
        a.prependBell()
        T.yes(a.signature != before)
        T.yes(a.plainText.hasPrefix("🔔"))
    }
}
